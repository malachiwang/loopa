import AppKit
import SwiftUI

/// Compact first-run flow inside the popover. Three steps, no website, no
/// account required — Loopa works before anything else happens. The footer
/// tells you honestly whether you're actually set up.
struct OnboardingView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Welcome to Loopa")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                Text("Music when your coding agents finish, pause, or need you.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            step(number: 1, title: "Connect an agent") {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Tool.widgetTools, id: \.rawValue) { tool in
                        OnboardingToolRow(tool: tool)
                    }
                    Text("Connect edits the tool's own config (with a backup). Simulate previews the result without recording anything.")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            step(number: 2, title: "Pick your sounds") {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(AgentSoundState.allCases, id: \.rawValue) { state in
                        SoundRow(state: state)
                    }
                    Text("Done and Paused come preloaded — hit ▶ to hear them. Change opens the full picker: local files, folders, or Spotify.")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            step(number: 3, title: "Optional account") {
                Text("Want gremlin stats, badges, and leaderboards later? Sign in from the Account section anytime. Loopa works fully without it.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 6) {
                Circle()
                    .fill(ready ? Color.green : Color.secondary.opacity(0.5))
                    .frame(width: 7, height: 7)
                Text(readiness)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Button {
                appState.stopPlayback(reason: "onboarding done", userInitiated: false)
                appState.completeOnboarding()
            } label: {
                Text("Start using Loopa")
                    .frame(maxWidth: .infinity)
            }
            .keyboardShortcut(.defaultAction)
        }
        .padding(14)
        .frame(width: 336)
        .onAppear { appState.refreshToolStatuses() }
    }

    private var connectedCount: Int {
        appState.toolStatuses.values.filter { $0 == .connected }.count
    }

    private var doneSoundReady: Bool {
        appState.data.config.doneSound.enabled && appState.soundIssue(for: .done) == nil
    }

    private var ready: Bool {
        connectedCount > 0 && doneSoundReady
    }

    private var readiness: String {
        let agents = connectedCount > 0
            ? "\(connectedCount) agent\(connectedCount == 1 ? "" : "s") connected"
            : "No agents connected yet"
        let sound = doneSoundReady ? "Done sound ready" : "Done sound needs attention"
        return "\(agents) · \(sound)"
    }

    private func step(number: Int, title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Step \(number) — \(title)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            content()
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
    }
}

/// One-line tool row for onboarding: real status + Connect/Simulate without
/// the full card.
struct OnboardingToolRow: View {
    @EnvironmentObject var appState: AppState
    let tool: Tool
    @State private var feedback: String?

    private var status: ToolStatus {
        appState.toolStatuses[tool] ?? .notConnected
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(tool.displayName)
                    .font(.caption.weight(.medium))
                    .frame(width: 84, alignment: .leading)
                StatePill(label: status.label, tint: status == .connected ? .green : .secondary)
                if status == .connected, appState.toolLastHeard[tool] != nil {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.caption2)
                        .foregroundStyle(.green)
                        .help("Loopa has heard real events from \(tool.displayName).")
                }
                Spacer()
                if tool.canAutoInstall, status != .connected {
                    Button(status == .stalePath ? "Repair" : "Connect") { install() }
                        .controlSize(.small)
                } else if !tool.canAutoInstall {
                    Button("Copy setup") { copySnippet() }
                        .controlSize(.small)
                }
                Button("Simulate") {
                    feedback = appState.simulateEvent(for: tool)
                }
                .controlSize(.small)
                .help("Plays your Done sound as if \(tool.displayName) just finished. Nothing is recorded.")
            }
            if let feedback {
                Text(feedback)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func install() {
        do {
            feedback = try tool.install()
        } catch {
            feedback = error.localizedDescription
        }
        appState.refreshToolStatuses()
    }

    private func copySnippet() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(tool.snippet, forType: .string)
        feedback = "Copied. \(tool.snippetInstructions)"
    }
}
