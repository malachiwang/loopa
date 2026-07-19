import AppKit
import SwiftUI

// MARK: - Connected agents

struct ToolsSection: View {
    @EnvironmentObject var appState: AppState
    @Binding var expanded: Bool

    var body: some View {
        ExpandableSection(expanded: $expanded) {
            HStack {
                Label("Connected agents", systemImage: "link")
                    .font(.callout.weight(.medium))
                Spacer()
                Text(connectedSummary)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        } content: {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Tool.widgetTools, id: \.rawValue) { tool in
                    ToolCard(tool: tool)
                }
            }
        }
        .onChange(of: expanded) { isOpen in
            if isOpen { appState.refreshToolStatuses() }
        }
    }

    private var connectedSummary: String {
        let connected = appState.toolStatuses.values.filter { $0 == .connected }.count
        return connected > 0 ? "\(connected) connected" : ""
    }
}

struct ToolCard: View {
    @EnvironmentObject var appState: AppState
    let tool: Tool
    @State private var showDetails = false
    @State private var feedback: String?

    private var status: ToolStatus {
        appState.toolStatuses[tool] ?? .notConnected
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Button {
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) { showDetails.toggle() }
                } label: {
                    HStack {
                        Image(systemName: showDetails ? "chevron.down" : "chevron.right")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                        Text(tool.displayName)
                            .font(.callout.weight(.medium))
                        Spacer()
                        StatePill(label: status.label, tint: statusTint)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                // One-click primary action right on the collapsed row.
                if status != .connected {
                    if tool.canAutoInstall {
                        Button(status == .stalePath ? "Update" : "Connect") { runInstall() }
                            .controlSize(.small)
                    } else {
                        Button("Copy setup") { copySnippet() }
                            .controlSize(.small)
                    }
                }
            }

            if showDetails {
                Text(tool.blurb)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                // Config on disk is one thing; a hook that actually reached us
                // is proof. Show which of the two we have.
                if status == .connected || status == .stalePath {
                    if let heard = appState.toolLastHeard[tool] {
                        Label("Last heard \(Format.relative(heard))", systemImage: "checkmark.circle.fill")
                            .font(.caption2)
                            .foregroundStyle(.green)
                    } else {
                        Label("Hooks installed, but Loopa hasn't heard from \(tool.displayName) yet. Run any prompt to confirm.", systemImage: "clock")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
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
        .padding(8)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
    }

    private var statusTint: Color {
        switch status {
        case .connected: return .green
        case .invalidConfig: return .red
        case .notConnected, .stalePath, .manualSetup, .experimental: return .secondary
        }
    }

    private func runInstall() {
        do {
            feedback = try tool.install()
        } catch {
            feedback = error.localizedDescription
        }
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

// MARK: - Account & website handoff

struct AccountSection: View {
    @EnvironmentObject var appState: AppState
    @Binding var expanded: Bool
    @State private var serverField = "http://localhost:3000"
    @State private var tokenField = ""
    @State private var busy = false
    @State private var feedback: String?

    var body: some View {
        ExpandableSection(expanded: $expanded) {
            HStack {
                Label("Account", systemImage: "person.crop.circle")
                    .font(.callout.weight(.medium))
                Spacer()
                Text(summary)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        } content: {
            VStack(alignment: .leading, spacing: 8) {
                if let account = appState.data.config.account {
                    signedInBody(account)
                } else {
                    signedOutBody
                }
                if let message = appState.syncMessage ?? feedback {
                    Text(message)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var summary: String {
        if appState.isSyncing { return "Syncing…" }
        if let account = appState.data.config.account { return "@\(account.username)" }
        return "Signed out"
    }

    private func signedInBody(_ account: AccountInfo) -> some View {
        let tickets = appState.todayStats().tickets
        return VStack(alignment: .leading, spacing: 6) {
            Text("Signed in as @\(account.username)")
                .font(.caption.weight(.medium))
            Text(tickets > 0
                 ? "You completed \(tickets) run\(tickets == 1 ? "" : "s") today. Want to see the damage?"
                 : "Stats, badges, and leaderboards live on the dashboard.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Open Dashboard") { openDashboard(account) }
                Button("Sync now") { runSync() }
                    .disabled(appState.isSyncing)
                Button("Sign out") { appState.signOut() }
            }
            .controlSize(.small)
        }
    }

    private var signedOutBody: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Optional. Want gremlin stats, badges, and leaderboards? Sign in — otherwise everything stays local.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
            TextField("Server", text: $serverField)
                .textFieldStyle(.roundedBorder)
                .font(.caption)
            TextField("Token (from the website's Settings page)", text: $tokenField)
                .textFieldStyle(.roundedBorder)
                .font(.caption)
            Button(busy ? "Signing in…" : "Sign in") { runSignIn() }
                .controlSize(.small)
                .disabled(busy || tokenField.isEmpty)
        }
    }

    private func openDashboard(_ account: AccountInfo) {
        if let url = URL(string: account.serverURL + "/dashboard") {
            NSWorkspace.shared.open(url)
        }
    }

    private func runSignIn() {
        busy = true
        feedback = nil
        let server = serverField
        let token = tokenField
        DispatchQueue.global(qos: .userInitiated).async {
            let result = appState.signInBlocking(server: server, token: token)
            DispatchQueue.main.async {
                busy = false
                feedback = result["message"] as? String
                if (result["ok"] as? Bool) == true { tokenField = "" }
            }
        }
    }

    private func runSync() {
        DispatchQueue.global(qos: .userInitiated).async {
            _ = appState.syncNowBlocking()
        }
    }
}
