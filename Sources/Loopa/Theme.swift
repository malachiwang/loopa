import SwiftUI

/// Loopa's one accent, used inside real windows (Settings, pickers): neutral
/// surfaces, orange as the signal color. Green is reserved for exactly one
/// meaning — verified by real traffic. The status-item menu deliberately uses
/// none of this: it is stock macOS.
extension Color {
    static let signal = Color.orange
}

extension ShapeStyle where Self == Color {
    static var signal: Color { .signal }
}

/// Compact status capsule for Settings rows and the sound picker.
struct StatePill: View {
    let label: String
    let tint: Color

    var body: some View {
        Text(label)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tint.opacity(0.15), in: Capsule())
            .foregroundStyle(tint)
    }
}
