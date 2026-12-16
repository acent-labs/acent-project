import Foundation
import CryptoKit

@main
struct UpdateRelease {
    enum Failure: Error {
        case invalidRelease, invalidBundle, invalidFeed, invalidFeedSignature, invalidSignature
    }

    static func main() {
        do {
            try run(Array(CommandLine.arguments.dropFirst()))
        } catch {
            let message = (error as? Failure).map { String(describing: $0) } ?? "input unavailable or malformed"
            FileHandle.standardError.write(Data("Update release rejected · \(message)\n".utf8))
            exit(1)
        }
    }

    static func run(_ args: [String]) throws {
        guard args.count >= 4, let policy = UpdatePolicy(repository: args[1]),
              let previous = UpdatePolicy.build(args[3]),
              let build = UpdatePolicy.releaseBuild(tag: args[2], previous: previous)
        else { throw Failure.invalidRelease }
        let version = UpdatePolicy.version(build)
        switch (args[0], args.count) {
        case ("plan", 4):
            print(policy.feed)
            print(policy.archive(build))
        case ("verify-source", 6):
            let bytes = try Data(contentsOf: URL(fileURLWithPath: args[4]))
            let commit = args[5]
            guard commit.utf8.count == 40, commit.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }),
                  let info = try PropertyListSerialization.propertyList(from: bytes, format: nil) as? [String: Any],
                  info["CFBundleIdentifier"] as? String == UpdatePolicy.bundleID,
                  info["CFBundleVersion"] as? String == String(build),
                  info["CFBundleShortVersionString"] as? String == version,
                  info["GitDeskPreviousBuild"] as? String == String(previous),
                  info["GitDeskSourceCommit"] as? String == commit else { throw Failure.invalidBundle }
        case ("lint", 6):
            let feed = try Data(contentsOf: URL(fileURLWithPath: args[4]))
            guard let size = Int(args[5]) else { throw Failure.invalidFeed }
            _ = try validate(feed, policy: policy, previous: previous, build: build, length: size)
        case ("configure", 6):
            let plist = URL(fileURLWithPath: args[4])
            let publicValue = try String(contentsOfFile: args[5], encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
            guard var info = try PropertyListSerialization.propertyList(from: Data(contentsOf: plist), format: nil) as? [String: Any],
                  let bytes = Data(base64Encoded: publicValue), bytes.count == 32, bytes.contains(where: { $0 != 0 })
            else { throw Failure.invalidBundle }
            let settings: [String: Any] = [
                "CFBundleVersion": String(build), "CFBundleShortVersionString": version,
                "ACENTProjectRepositoryTransition": true,
                "SUFeedURL": policy.feed, "SUPublicEDKey": publicValue,
                "SUEnableAutomaticChecks": true, "SUScheduledCheckInterval": 21600,
                "SUAutomaticallyUpdate": false, "SUAllowsAutomaticUpdates": false,
                "SURequireSignedFeed": true, "SURequireFeedBundleIdentifier": true,
                "SUVerifyUpdateBeforeExtraction": true, "SUShowReleaseNotes": false,
                "SUSendProfileInfo": false
            ]
            info.merge(settings) { _, new in new }
            guard UpdatePolicy.configuration(info) != nil else { throw Failure.invalidBundle }
            try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: plist, options: .atomic)
        case ("verify", 7), ("verify-upgrade", 7), ("verify-asset", 7):
            let encoded: String
            if args[0] == "verify-asset" {
                encoded = try String(contentsOfFile: args[4], encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                let infoData = try Data(contentsOf: URL(fileURLWithPath: args[4]))
                let trustedBuild = args[0] == "verify-upgrade" ? previous : build
                guard let info = try PropertyListSerialization.propertyList(from: infoData, format: nil) as? [String: Any],
                      let config = UpdatePolicy.configuration(info), config.build == trustedBuild,
                      let value = info["SUPublicEDKey"] as? String else { throw Failure.invalidBundle }
                if args[0] == "verify-upgrade" {
                    guard config.policy.allowedUpdateRepositories.contains(policy.repository)
                    else { throw Failure.invalidBundle }
                } else {
                    guard config.policy.feed == policy.feed else { throw Failure.invalidBundle }
                }
                encoded = value
            }
            guard let raw = Data(base64Encoded: encoded), raw.count == 32, raw.contains(where: { $0 != 0 })
            else { throw Failure.invalidSignature }
            let verifier = try Curve25519.Signing.PublicKey(rawRepresentation: raw)
            let feed = try Data(contentsOf: URL(fileURLWithPath: args[5]))
            let payload = try verifiedFeed(feed, using: verifier)
            let archive = try Data(contentsOf: URL(fileURLWithPath: args[6]), options: .mappedIfSafe)
            let signature = try validate(payload, policy: policy, previous: previous, build: build, length: archive.count)
            guard verifier.isValidSignature(signature, for: archive) else { throw Failure.invalidSignature }
        default:
            throw Failure.invalidRelease
        }
    }

    static func verifiedFeed(_ data: Data, using verifier: Curve25519.Signing.PublicKey) throws -> Data {
        let marker = Data("<!-- sparkle-signatures:\n".utf8)
        guard data.count <= 1_048_576, let range = data.range(of: marker),
              let trailer = String(data: data[range.upperBound...], encoding: .ascii)
        else { throw Failure.invalidFeedSignature }
        let lines = trailer.components(separatedBy: "\n")
        guard lines.count == 4, lines[0].hasPrefix("edSignature: "),
              lines[1] == "length: \(range.lowerBound)", lines[2] == "-->", lines[3].isEmpty,
              let signature = Data(base64Encoded: String(lines[0].dropFirst("edSignature: ".count))),
              signature.count == 64, lines[0] == "edSignature: " + signature.base64EncodedString()
        else { throw Failure.invalidFeedSignature }
        let payload = data.prefix(range.lowerBound)
        guard verifier.isValidSignature(signature, for: payload) else { throw Failure.invalidFeedSignature }
        return payload
    }

    static func validate(_ data: Data, policy: UpdatePolicy, previous: Int, build: Int, length: Int) throws -> Data {
        guard data.count <= 1_048_576, let xml = String(data: data, encoding: .utf8),
              !xml.contains("<!DOCTYPE"), !xml.contains("<!ENTITY"), length > 0 else { throw Failure.invalidFeed }
        let doc = try XMLDocument(xmlString: xml, options: .nodeLoadExternalEntitiesNever)
        let ns = "http://www.andymatuschak.org/xml-namespaces/sparkle"
        func one(_ parent: XMLElement, _ name: String, sparkle: Bool = false) throws -> XMLElement {
            let children = sparkle ? parent.elements(forLocalName: name, uri: ns) : parent.elements(forName: name)
            guard children.count == 1 else { throw Failure.invalidFeed }
            return children[0]
        }
        guard let root = doc.rootElement(), root.name == "rss" else { throw Failure.invalidFeed }
        let channel = try one(root, "channel")
        let item = try one(channel, "item")
        let archive = try one(item, "enclosure")
        guard try one(channel, "bundleIdentifier", sparkle: true).stringValue == UpdatePolicy.bundleID,
              let number = try one(item, "version", sparkle: true).stringValue, number == String(build),
              let version = try one(item, "shortVersionString", sparkle: true).stringValue,
              let url = archive.attribute(forName: "url")?.stringValue,
              policy.accepts(current: previous, build: number, version: version, archiveURL: url, length: UInt64(length)),
              archive.attribute(forName: "length")?.stringValue == String(length),
              let encoded = archive.attribute(forLocalName: "edSignature", uri: ns)?.stringValue,
              let signature = Data(base64Encoded: encoded), signature.count == 64
        else { throw Failure.invalidFeed }
        return signature
    }
}
