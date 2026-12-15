import Foundation

struct UpdatePolicy {
    #if GIT_DESK_SPARKLE_TEST
    static let bundleID = "app.git-desk.mac.sparkle-test"
    #else
    static let bundleID = "app.git-desk.mac"
    #endif
    static let minimumBuild = 9
    let repository = "acent-labs/git-desk"

    init?(repository: String) {
        guard repository == self.repository else { return nil }
    }

    init?(feed: String) {
        guard feed == self.feed else { return nil }
    }

    var feed: String { "https://github.com/\(repository)/releases/latest/download/appcast.xml" }

    static func build(_ value: String) -> Int? {
        guard let number = Int(value), (1...9999).contains(number), String(number) == value else { return nil }
        return number
    }

    static func version(_ build: Int) -> String { "0.5.\(build)" }

    static func releaseBuild(tag: String, previous: Int) -> Int? {
        guard let next = build(String(tag.dropFirst("v0.5.".count))), tag == "v" + version(next),
              next >= minimumBuild, next > previous else { return nil }
        return next
    }

    func archive(_ build: Int) -> String {
        let version = Self.version(build)
        return "https://github.com/\(repository)/releases/download/v\(version)/Git-Desk-\(version)-macOS.zip"
    }

    func accepts(current: Int, build: String, version: String, archiveURL: String, length: UInt64) -> Bool {
        guard let next = Self.build(build), next >= Self.minimumBuild, next > current,
              version == Self.version(next), length > 0 else { return false }
        return archiveURL == archive(next)
    }

    static func configuration(_ info: [String: Any]) -> (policy: Self, build: Int)? {
        guard info["CFBundleIdentifier"] as? String == bundleID,
              let number = info["CFBundleVersion"] as? String, let current = build(number),
              current >= minimumBuild, info["CFBundleShortVersionString"] as? String == version(current),
              let url = info["SUFeedURL"] as? String, let policy = Self(feed: url),
              info["SURequireSignedFeed"] as? Bool == true,
              info["SURequireFeedBundleIdentifier"] as? Bool == true,
              info["SUVerifyUpdateBeforeExtraction"] as? Bool == true,
              info["SUAutomaticallyUpdate"] as? Bool == false,
              info["SUAllowsAutomaticUpdates"] as? Bool == false else { return nil }
        return (policy, current)
    }
}
