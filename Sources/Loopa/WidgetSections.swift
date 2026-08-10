import AppKit
import SwiftUI

// MARK: - Agent rows (Settings → Agents)

struct ToolCard: View {
    @EnvironmentObject var appState: AppState
    let tool: Tool
    @State private var showDetails = false
    @State private var feedback: String?

    private var status: ToolStatus {
        appState.toolStatuses[tool] ?? .notConnected
    }

    private var heard: Date? {
        appState.toolLastHeard[tool]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Button {
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) { showDetails.toggle() }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: showDetails ? "chevron.down" : "chevron.right")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                        Text(tool.displayName)
                            .font(.callout.weight(.medium))
                        Spacer()
                        // Real traffic is the proof, so it lives on the row:
                        // a hook that has actually reached Loopa shows when.
                        if status == .connected, let heard {
                            Text("heard \(Format.relative(heard))")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        rowStatus
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                // One-click primary action right on the collapsed row.
                if tool.canAutoInstall, status == .notConnected || status == .invalidConfig {
                    Button("Connect") { runInstall() }
                        .controlSize(.small)
                } else if status == .stalePath {
                    if tool.canAutoInstall {
                        Button("Repair") { runInstall() }
                            .controlSize(.small)
                    } else {
                        Button("Copy setup") { copySnippet() }
                            .controlSize(.small)
                    }
                } else if !tool.canAutoInstall, status == .manualSetup || status == .experimental {
                    Button("Copy setup") { copySnippet() }
                        .controlSize(.small)
                }
            }

            if let caption = rowCaption {
                Text(caption)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if showDetails {
                Text(tool.blurb)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if let note = expandedNote {
                    Text(note)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 6) {
                    if tool.canAutoInstall {
                        Button(status == .stalePath ? "Repair" : "Connect") { runInstall() }
                            .disabled(status == .connected)
                        if status == .connected || status == .stalePath {
                            Button("Uninstall") { runUninstall() }
                        }
                    } else {
                        Button("Copy setup") { copySnippet() }
                    }
                    Button("Simulate") { runSimulate() }
                        .help("Plays your Done sound as if \(tool.displayName) just finished. Nothing is recorded.")
                }
                .controlSize(.small)

                DisclosureGroup("Advanced") {
                    VStack(alignment: .leading, spacing: 6) {
                        ScrollView {
                            Text(tool.snippet)
                                .font(.system(size: 9.5, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(6)
                        }
                        .frame(height: 72)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
                        Text(tool.snippetInstructions)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .fixedSize(horizontal: false, vertical: true)
                        if tool.canAutoInstall {
                            Button("Copy snippet") { copySnippet() }
                                .controlSize(.small)
                        }
                    }
                    .padding(.top, 4)
                }
                .font(.caption2)

                if let feedback {
                    Text(feedback)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.vertical, 2)
    }

    /// Pills only where they carry meaning: verified green, attention orange.
    /// Everything routine is quiet text — no badge soup.
    @ViewBuilder
    private var rowStatus: some View {
        switch status {
        case .connected:
            if heard != nil {
                StatePill(label: "Connected", tint: .green)
            } else {
                StatePill(label: "Installed", tint: .secondary)
            }
        case .stalePath, .invalidConfig:
            StatePill(label: status.label, tint: .signal)
        case .notConnected, .notInstalled, .manualSetup, .experimental:
            Text(status.label)
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }

    /// Expanded-only explanation for states that need one — kept out of the
    /// compact row so the main screen stays a clean status list.
    private var expandedNote: String? {
        switch status {
        case .notInstalled:
            return tool.canAutoInstall
                ? "Loopa didn't find \(tool.displayName) on this Mac. Install it, then Connect. (If it lives somewhere unusual, Connect still works.)"
                : "Loopa didn't find \(tool.displayName) on this Mac. Install it, then use Copy setup to add the wrapper to your shell."
        case .manualSetup where tool == .codex:
            return "Codex allows only one notification program and another app is already using it, so Loopa won't overwrite it. Free up Codex's notify setting, then Connect."
        case .manualSetup:
            return "\(tool.displayName) has no hook API Loopa can edit safely. Use Copy setup to add a shell wrapper."
        default:
            return nil
        }
    }

    /// The one-line explanation for any state that needs one; nil when the
    /// row speaks for itself.
    private var rowCaption: String? {
        switch status {
        case .connected where heard == nil:
            return "Hooks installed — waiting for the first real \(tool.displayName) event to confirm."
        case .stalePath:
            return "The hook points at an old Loopa binary. Repair fixes it in place."
        case .invalidConfig:
            return "\(tool.displayName)'s config file isn't valid — Loopa won't touch it. Fix the file, then Connect."
        default:
            return nil
        }
    }

    private func runInstall() {
        do {
            feedback = try tool.install()
        } catch {
            feedback = error.localizedDescription
        }
        showDetails = true // the result must be visible, not tucked away
        appState.refreshToolStatuses()
    }

    private func runUninstall() {
        do {
            feedback = try tool.uninstall()
        } catch {
            feedback = error.localizedDescription
        }
        appState.refreshToolStatuses()
    }

    private func runSimulate() {
        feedback = appState.simulateEvent(for: tool)
    }

    private func copySnippet() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(tool.snippet, forType: .string)
        feedback = "Copied. \(tool.snippetInstructions)"
    }
}
