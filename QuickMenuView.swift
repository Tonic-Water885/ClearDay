import SwiftUI

struct QuickMenuView: View {
    let onSelectCalendar: () -> Void
    let onSelectTodos: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 12) {
            menuButton(title: "Calendar", systemImage: "calendar", tint: Color.blue, action: onSelectCalendar)
            menuButton(title: "To-do List", systemImage: "checkmark.circle", tint: Color.green, action: onSelectTodos)
        }
        .padding(16)
        .frame(maxWidth: 340)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(Color.white.opacity(colorScheme == .dark ? 0.2 : 0.35), lineWidth: 1)
                )
        )
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
    }

    private func menuButton(title: String, systemImage: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Circle()
                    .fill(tint.opacity(0.2))
                    .frame(width: 34, height: 34)
                    .overlay(
                        Image(systemName: systemImage)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(tint)
                    )

                Text(title)
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundColor(colorScheme == .dark ? .white : .black)

                Spacer(minLength: 0)

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.secondary)
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 12)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.white.opacity(colorScheme == .dark ? 0.08 : 0.7))
            )
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    QuickMenuView(onSelectCalendar: {}, onSelectTodos: {})
        .padding()
        .background(Color.black.opacity(0.2))
}
