import Foundation

struct UpdatePolicy {
    #if ACENT_PROJECT_SPARKLE_TEST
    static let bundleID = "app.git-desk.mac.sparkle-test"
    #else
    static let bundleID = "app.git-desk.mac"
    #endif
    static let minimumBuild = 9
    static let legacyRepository = "acent-labs/git-desk"
    static let renamedRepository = "acent-labs/acent-project"
    static let repositories = [legacyRepository, renamedRepository]
    let repository: String
    private let supportsRename: Bool

    init?(repository: String) {
        guard Self.repositories.contains(repository) else { return nil }
        self.repository = repository
        supportsRename = false
    }

    init?(feed: String, supportsRename: Bool = false) {
        guard let policy = Self.repositories.compactMap({ Self(repository: $0) }).first(where: { $0.feed == feed })
        else { return nil }
        repository = policy.repository
        self.supportsRename = supportsRename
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
        let product = repository == Self.legacyRepository ? "Git-Desk" : "ACENT-Project"
        return "https://github.com/\(repository)/releases/download/v\(version)/\(product)-\(version)-macOS.zip"
    }

    var allowedUpdateRepositories: [String] { supportsRename ? Self.repositories : [repository] }

    func acceptsSignedUpdate(current: Int, build: String, version: String, archiveURL: String, length: UInt64) -> Bool {
        allowedUpdateRepositories.contains { name in
            Self(repository: name)?.accepts(current: current, build: build, version: version,
                                           archiveURL: archiveURL, length: length) == true
        }
    }

    func accepts(current: Int, build: String, version: String, archiveURL: String, length: UInt64) -> Bool {
        guard let next = Self.build(build), next >= Self.minimumBuild, next > current,
              version == Self.version(next), length > 0 else { return false }
        return archiveURL == archive(next)
    }

    static func configuration(_ info: [String: Any]) -> (policy: Self, build: Int)? {
        let supportsRename = info["ACENTProjectRepositoryTransition"] as? Bool == true
        guard info["CFBundleIdentifier"] as? String == bundleID,
              let number = info["CFBundleVersion"] as? String, let current = build(number),
              current >= minimumBuild, info["CFBundleShortVersionString"] as? String == version(current),
              let url = info["SUFeedURL"] as? String, let policy = Self(feed: url, supportsRename: supportsRename),
              info["SURequireSignedFeed"] as? Bool == true,
              info["SURequireFeedBundleIdentifier"] as? Bool == true,
              info["SUVerifyUpdateBeforeExtraction"] as? Bool == true,
              info["SUAutomaticallyUpdate"] as? Bool == false,
              info["SUAllowsAutomaticUpdates"] as? Bool == false else { return nil }
        return (policy, current)
    }
}
