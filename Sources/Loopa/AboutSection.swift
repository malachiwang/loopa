import AppKit
import ServiceManagement
import SwiftUI

// MARK: - Launch at Login

/// Native Launch at Login via SMAppService (macOS 13+). Only meaningful for
/// the packaged app: login items need a stable .app bundle, so the bare dev
/// binary shows an honest unavailable note instead of a toggle that can't
/// stick. The toggle reflects what macOS reports, never what we asked for.
@MainActor
final class LaunchAtLogin: ObservableObject {
    @Published private(set) var enabled = false
    @Published var note: String?

    var available: Bool { LoopaVersion.isBundled }

    init() { refresh() }

    func refresh() {
        guard available else { return }
        enabled = SMAppService.mainApp.status == .enabled
    }

    func set(_ on: Bool) {
        guard available else { return }
        note = nil
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            note = "macOS declined: \(error.localizedDescription)"
        }
        // Trust the system's answer, not our intent.
        let status = SMAppService.mainApp.status
        enabled = status == .enabled
        if on, !enabled, note == nil {
            note = status == .requiresApproval
                ? "Waiting for approval — allow Loopa in System Settings → General → Login Items."
                : "macOS did not enable it. Check System Settings → General → Login Items."
        }
    }
}

// MARK: - Update check

/// Manual, user-initiated update check against the project's real GitHub
/// releases feed. Never automatic — signed-out Loopa still makes zero network
/// requests unless you press the button, and a 404 (no public releases yet)
/// is reported as exactly that.
@MainActor
final class UpdateChecker: ObservableObject {
    @Published var checking = false
    @Published var result: String?
    @Published var latestURL: URL?

    func check() async {
        checking = true
        result = nil
        latestURL = nil
        defer { checking = false }
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/malachiwang/loopa/releases/latest")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 10
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                result = "GitHub returned something unrecognizable. Try again later."
                return
            }
            if http.statusCode == 404 {
                result = "No published releases yet — updates are manual, and this build is as current as it gets."
                return
            }
            guard 200..<300 ~= http.statusCode else {
                result = "GitHub answered \(http.statusCode). Try again later."
                return
            }
            struct Release: Decodable { let tag_name: String; let html_url: String }
            let release = try JSONDecoder().decode(Release.self, from: data)
            let latest = release.tag_name.hasPrefix("v") ? String(release.tag_name.dropFirst()) : release.tag_name
            if Self.isNewer(latest, than: LoopaVersion.current) {
                result = "Loopa \(latest) is available — you're on \(LoopaVersion.current)."
                latestURL = URL(string: release.html_url)
            } else {
                result = "You're up to date (\(LoopaVersion.current))."
            }
        } catch {
            result = "Couldn't reach GitHub: \(error.localizedDescription)"
        }
    }

    static func isNewer(_ candidate: String, than current: String) -> Bool {
        let a = candidate.split(separator: ".").compactMap { Int($0) }
        let b = current.split(separator: ".").compactMap { Int($0) }
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0
            let y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }
}

// MARK: - Diagnostics

/// Safe by construction: versions, OS, connection states, readiness
/// categories, queue depth, today's counters. No paths, filenames, tokens,
/// prompts, or hook contents — pasteable straight into a bug report.
enum LoopaDiagnostics {
    @MainActor
    static func copy(appState: AppState) {
        let today = appState.todayStats()
        var lines = [
            LoopaVersion.displayLine,
            LoopaVersion.buildKindLabel,
            "macOS \(ProcessInfo.processInfo.operatingSystemVersionString)",
            "Menu bar icon: \(appState.isStatusItemVisible?() == true ? "visible" : "hidden (menu bar full or full-screen app?)")",
            "Event channel: \(appState.ipcAvailable ? "listening" : "FAILED — hooks cannot reach the app")",
            "Playback: \(appState.stateLabel)\(appState.playbackPath.map { " — \($0.rawValue)" } ?? "")",
            "Today: \(today.tickets) ticket(s), permission idle \(Format.duration(today.permissionIdle)), post-ticket idle \(Format.duration(today.postTicketIdle))",
        ]
        for state in AgentSoundState.allCases {
            lines.append(soundDiagnostic(state, appState: appState))
        }
        for tool in Tool.widgetTools {
            let status = (appState.toolStatuses[tool] ?? .notConnected).label
            let heard = appState.toolLastHeard[tool].map { "heard \(Format.relative($0))" } ?? "never heard"
            lines.append("\(tool.displayName): \(status), \(heard)")
        }
        lines.append("Spotify: \(SpotifyAuthManager.shared.readinessSummary)")
        if let fallback = appState.lastWebFallbackReason {
            lines.append("Spotify Web fallback used: \(fallback)")
        }
        lines.append("Pending triggers: \(Persistence.loadPendingTriggers().count)")
        lines.append("Unsynced events: \(appState.unsyncedEventCount)")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
    }

    /// Assignment health without content: the source *kind* and whether it
    /// would play — never a filename, folder name, or track title.
    private static func soundDiagnostic(_ state: AgentSoundState, appState: AppState) -> String {
        let setting = appState.data.config.sound(for: state)
        guard setting.enabled else { return "\(state.label) sound: off" }
        let kind = switch setting.kind {
        case .builtInPing: "built-in ping"
        case .builtInAlarm: "built-in alarm"
        case .localFile: "local file"
        case .localFolderPlaylist: "folder playlist"
        case .spotify: "Spotify track"
        case .appleMusicExperimental, .spotifyFuture: "unavailable source"
        }
        let health = appState.soundIssue(for: state) == nil ? "ok" : "broken — would fall back to Loopa Ping"
        return "\(state.label) sound: \(kind) (\(health))"
    }
}
