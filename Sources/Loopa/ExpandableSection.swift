import SwiftUI

/// Stable disclosure primitive for the widget. Intrinsic SwiftUI height and
/// AppKit window resizing do not animate in lockstep reliably, so expansion is
/// intentionally instant. NSPopover follows the hosting controller's updated
/// preferred content size as content grows downward from the status item.
struct ExpandableSection<Label: View, Content: View>: View {
    @Binding var expanded: Bool
    @ViewBuilder let label: () -> Label
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    expanded.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                    label()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expanded {
                content()
                    .padding(.top, 8)
            }
        }
        .transaction { $0.disablesAnimations = true }
    }
}

/// Keeps file-picker call sites explicit while native NSPopover owns normal
/// transient dismissal behavior.
@discardableResult
func withPanelHeldOpen<T>(_ work: () -> T) -> T {
    work()
}
