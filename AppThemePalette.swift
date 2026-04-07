import SwiftUI

struct AppThemePalette {
    let lightTop: Color
    let lightBottom: Color
    let darkTop: Color
    let darkBottom: Color
    let accent: Color

    func gradient(for colorScheme: ColorScheme) -> LinearGradient {
        LinearGradient(
            colors: colorScheme == .dark ? [darkTop, darkBottom] : [lightTop, lightBottom],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

extension AppIcon {
    static func current(from rawValue: String) -> AppIcon {
        AppIcon(rawValue: rawValue) ?? .primary
    }

    var themePalette: AppThemePalette {
        switch self {
        case .primary:
            return AppThemePalette(
                lightTop: Color(red: 0.94, green: 0.97, blue: 1.0),
                lightBottom: Color(red: 0.99, green: 0.995, blue: 1.0),
                darkTop: Color(red: 0.08, green: 0.1, blue: 0.14),
                darkBottom: Color(red: 0.1, green: 0.12, blue: 0.18),
                accent: Color(red: 0.2, green: 0.45, blue: 0.9)
            )
        case .green:
            return AppThemePalette(
                lightTop: Color(red: 0.93, green: 0.98, blue: 0.95),
                lightBottom: Color(red: 0.98, green: 1.0, blue: 0.985),
                darkTop: Color(red: 0.06, green: 0.12, blue: 0.1),
                darkBottom: Color(red: 0.08, green: 0.16, blue: 0.13),
                accent: Color(red: 0.22, green: 0.65, blue: 0.45)
            )
        case .orange:
            return AppThemePalette(
                lightTop: Color(red: 1.0, green: 0.96, blue: 0.92),
                lightBottom: Color(red: 1.0, green: 0.985, blue: 0.96),
                darkTop: Color(red: 0.14, green: 0.09, blue: 0.06),
                darkBottom: Color(red: 0.18, green: 0.11, blue: 0.07),
                accent: Color(red: 0.92, green: 0.52, blue: 0.24)
            )
        case .pink:
            return AppThemePalette(
                lightTop: Color(red: 1.0, green: 0.94, blue: 0.97),
                lightBottom: Color(red: 1.0, green: 0.985, blue: 0.99),
                darkTop: Color(red: 0.13, green: 0.07, blue: 0.11),
                darkBottom: Color(red: 0.17, green: 0.08, blue: 0.14),
                accent: Color(red: 0.9, green: 0.38, blue: 0.62)
            )
        case .purple:
            return AppThemePalette(
                lightTop: Color(red: 0.96, green: 0.94, blue: 1.0),
                lightBottom: Color(red: 0.99, green: 0.98, blue: 1.0),
                darkTop: Color(red: 0.09, green: 0.07, blue: 0.14),
                darkBottom: Color(red: 0.12, green: 0.08, blue: 0.18),
                accent: Color(red: 0.56, green: 0.44, blue: 0.92)
            )
        case .yellow:
            return AppThemePalette(
                lightTop: Color(red: 1.0, green: 0.98, blue: 0.92),
                lightBottom: Color(red: 1.0, green: 0.995, blue: 0.97),
                darkTop: Color(red: 0.13, green: 0.11, blue: 0.05),
                darkBottom: Color(red: 0.17, green: 0.14, blue: 0.06),
                accent: Color(red: 0.88, green: 0.7, blue: 0.2)
            )
        }
    }
}
