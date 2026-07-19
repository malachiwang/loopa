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

// MARK: - About section

/// The compact "who am I, am I current, is this build trustworthy" corner:
/// version + build kind, Launch at Login, a manual update check, links to the
/// setup guide and privacy policy when a server is known, and copyable
/// diagnostics that are safe by construction.
struct AboutSection: View {
    @EnvironmentObject var appState: AppState
    @Binding var expanded: Bool
    @StateObject private var launch = LaunchAtLogin()
    @StateObject private var updates = UpdateChecker()
    @State private var copied = false

    var body: some View {
        ExpandableSection(expanded: $expanded) {
            HStack {
                Label("About Loopa", systemImage: "info.circle")
                    .font(.callout.weight(.medium))
                Spacer()
                Text("v\(LoopaVersion.current)")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
            }
        } content: {
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(LoopaVersion.displayLine)
                        .font(.caption.weight(.medium))
                    Text(LoopaVersion.buildKindLabel)
                        .font(.caption2)
                        .foregroundStyle(LoopaVersion.isSignedBuild ? Color.secondary : Color.orange)
                    if LoopaVersion.isBundled, !LoopaVersion.isSignedBuild {
                        Text("macOS warns once on first open of unsigned builds — that's Gatekeeper doing its job, not a malfunction.")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if launch.available {
                    VStack(alignment: .leading, spacing: 2) {
                        Toggle("Launch at login", isOn: Binding(
                            get: { launch.enabled },
                            set: { launch.set($0) }
                        ))
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .font(.caption)
                        Text("So the music is already armed when the first agent finishes.")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                        if let note = launch.note {
                            Text(note)
                                .font(.caption2)
                                .foregroundStyle(.orange)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                } else {
                    Text("Launch at login needs the packaged app (scripts/build-app.sh) — macOS login items require a real .app bundle.")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 6) {
                    Button(updates.checking ? "Checking…" : "Check for updates") {
                        Task { await updates.check() }
                    }
                    .disabled(updates.checking)
                    if let url = updates.latestURL {
                        Button("Get it") { NSWorkspace.shared.open(url) }
                    }
                    Button(copied ? "Copied" : "Copy diagnostics") { copyDiagnostics() }
                }
                .controlSize(.small)
                if let result = updates.result {
                    Text(result)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text("Checking contacts GitHub only when you click it. Loopa never uploads code, prompts, or file paths.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)

                if let account = appState.data.config.account {
                    HStack(spacing: 6) {
                        serverLink("Setup guide", path: "/download", account: account)
                        serverLink("Privacy", path: "/privacy", account: account)
                    }
                    .controlSize(.small)
                }
            }
        }
    }

    private func serverLink(_ label: String, path: String, account: AccountInfo) -> some View {
        Button(label) {
            if let url = URL(string: account.serverURL + path) {
                NSWorkspace.shared.open(url)
            }
        }
    }

    /// Safe by construction: versions, OS, connection states, queue depth.
    /// No paths, tokens, prompts, or hook contents.
    private func copyDiagnostics() {
        var lines = [
            LoopaVersion.displayLine,
            LoopaVersion.buildKindLabel,
            "macOS \(ProcessInfo.processInfo.operatingSystemVersionString)",
            "Playback: \(appState.stateLabel)",
        ]
        for tool in Tool.widgetTools {
            let status = (appState.toolStatuses[tool] ?? .notConnected).label
            let heard = appState.toolLastHeard[tool].map { "heard \(Format.relative($0))" } ?? "never heard"
            lines.append("\(tool.displayName): \(status), \(heard)")
        }
        lines.append("Unsynced events: \(appState.unsyncedEventCount)")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
        copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copied = false }
    }
}
