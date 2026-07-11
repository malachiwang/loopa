import SwiftUI

/// Compact first-run flow inside the popover. Three steps, no website, no
/// account required — Loopa works before anything else happens.
struct OnboardingView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Welcome to Loopa")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                Text("Music for your coding agents.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            step(number: 1, title: "Pick sounds") {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(AgentSoundState.allCases, id: \.rawValue) { state in
                        SoundRow(state: state)
                    }
                    Text("Done and Paused come preloaded. Hit ▶ to hear them. Working is off by default.")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            step(number: 2, title: "Connect agents") {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Tool.widgetTools, id: \.rawValue) { tool in
                        OnboardingToolRow(tool: tool)
                    }
                }
            }

            step(number: 3, title: "Optional account") {
                Text("Want gremlin stats, badges, and leaderboards later? Sign in from the Account section anytime. Loopa works fully without it.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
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

/// One-line tool row for onboarding: status + Connect/Test without the full card.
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
                Spacer()
                if tool.canAutoInstall, status != .connected {
                    Button(status == .stalePath ? "Repair" : "Connect") { install() }
                        .controlSize(.small)
                } else if !tool.canAutoInstall {
                    Button("Copy setup") { copySnippet() }
                        .controlSize(.small)
                }
                Button("Test") {
                    feedback = appState.handleEvent(type: .completion, event: tool.eventName, source: tool.source)
                }
                .controlSize(.small)
            }
            if let feedback {
                Text(feedback)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(2)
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
