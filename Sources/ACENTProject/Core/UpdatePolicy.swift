import Foundation

package struct UpdatePolicy {
    #if ACENT_PROJECT_SPARKLE_TEST
    package static let bundleID = "app.git-desk.mac.sparkle-test"
    #else
    package static let bundleID = "app.git-desk.mac"
    #endif
    package static let minimumBuild = 9
    package static let minimumMinor = 5
    package static let legacyRepository = "acent-labs/git-desk"
    package static let renamedRepository = "acent-labs/acent-project"
    package static let repositories = [legacyRepository, renamedRepository]
    package let repository: String
    private let supportsRename: Bool

    package init?(repository: String) {
        guard Self.repositories.contains(repository) else { return nil }
        self.repository = repository
        supportsRename = false
    }

    package init?(feed: String, supportsRename: Bool = false) {
        guard let policy = Self.repositories.compactMap({ Self(repository: $0) }).first(where: { $0.feed == feed })
        else { return nil }
        repository = policy.repository
        self.supportsRename = supportsRename
    }

    package var feed: String { "https://github.com/\(repository)/releases/latest/download/appcast.xml" }

    package static func build(_ value: String) -> Int? {
        guard let number = Int(value), (1...9999).contains(number), String(number) == value else { return nil }
        return number
    }

    package static func version(_ value: String, build: Int) -> Bool {
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0] == "0", let minor = Int(parts[1]), String(minor) == parts[1],
              (minimumMinor...999).contains(minor) else { return false }
        return parts[2] == String(build)
    }

    package static func release(tag: String, previous: Int) -> (version: String, build: Int)? {
        guard tag.hasPrefix("v") else { return nil }
        let version = String(tag.dropFirst())
        guard let last = version.split(separator: ".").last, let next = build(String(last)),
              Self.version(version, build: next), next >= minimumBuild, next > previous else { return nil }
        return (version, next)
    }

    package func archive(_ version: String) -> String {
        let product = repository == Self.legacyRepository ? "Git-Desk" : "ACENT-Project"
        return "https://github.com/\(repository)/releases/download/v\(version)/\(product)-\(version)-macOS.zip"
    }

    package var allowedUpdateRepositories: [String] { supportsRename ? Self.repositories : [repository] }

    package func acceptsSignedUpdate(current: Int, build: String, version: String, archiveURL: String, length: UInt64) -> Bool {
        allowedUpdateRepositories.contains { name in
            Self(repository: name)?.accepts(current: current, build: build, version: version,
                                           archiveURL: archiveURL, length: length) == true
        }
    }

    package func accepts(current: Int, build: String, version: String, archiveURL: String, length: UInt64) -> Bool {
        guard let next = Self.build(build), next >= Self.minimumBuild, next > current,
              Self.version(version, build: next), length > 0 else { return false }
        return archiveURL == archive(version)
    }

    package static func configuration(_ info: [String: Any]) -> (policy: Self, build: Int)? {
        let supportsRename = info["ACENTProjectRepositoryTransition"] as? Bool == true
        guard info["CFBundleIdentifier"] as? String == bundleID,
              let number = info["CFBundleVersion"] as? String, let current = build(number),
              current >= minimumBuild, let shortVersion = info["CFBundleShortVersionString"] as? String, version(shortVersion, build: current),
              let url = info["SUFeedURL"] as? String, let policy = Self(feed: url, supportsRename: supportsRename),
              info["SURequireSignedFeed"] as? Bool == true,
              info["SURequireFeedBundleIdentifier"] as? Bool == true,
              info["SUVerifyUpdateBeforeExtraction"] as? Bool == true,
              info["SUAutomaticallyUpdate"] as? Bool == false,
              info["SUAllowsAutomaticUpdates"] as? Bool == false else { return nil }
        return (policy, current)
    }
}
