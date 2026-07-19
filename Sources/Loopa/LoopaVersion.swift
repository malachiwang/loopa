import Foundation

/// Version identity, one source of truth at runtime.
///
/// The compiled fallback below must match the VERSION file at the repo root —
/// scripts/build-app.sh fails the packaging build if they drift. A packaged
/// Loopa.app reads its Info.plist (stamped from VERSION and the git commit
/// count at packaging time); the bare `swift build` binary uses the fallback.
enum LoopaVersion {
    /// Compiled fallback for the unpackaged binary (no bundle plist).
    static let fallback = "0.7.0"

    static var current: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? fallback
    }

    /// Packaging stamps the git commit count here; nil for bare binaries.
    static var build: String? {
        guard isBundled else { return nil }
        return Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
    }

    /// True when running from a packaged Loopa.app rather than `swift build`.
    static var isBundled: Bool {
        Bundle.main.bundleURL.pathExtension == "app"
    }

    /// Stamped true by package-dmg.sh just before Developer ID signing, so
    /// the app can say honestly which kind of build it is.
    static var isSignedBuild: Bool {
        (Bundle.main.object(forInfoDictionaryKey: "LoopaSignedBuild") as? Bool) == true
    }

    static var displayLine: String {
        var line = "Loopa \(current)"
        if let build { line += " (build \(build))" }
        return line
    }

    static var buildKindLabel: String {
        if !isBundled { return "Development run (unpackaged binary)" }
        return isSignedBuild ? "Signed release build" : "Unsigned development build"
    }
}
