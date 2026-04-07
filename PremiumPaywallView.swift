import SwiftUI

struct PremiumPaywallView: View {
    enum Source {
        case welcome
        case sync
        case appIcons
        case settings
        case managePurchase

        var eyebrow: String {
            switch self {
            case .welcome:
                return "Get more from ClearDay"
            case .sync:
                return "Unlock sync"
            case .appIcons:
                return "Unlock custom icons"
            case .settings:
                return "Upgrade ClearDay"
            case .managePurchase:
                return "ClearDay Pro"
            }
        }

        var title: String {
            switch self {
            case .welcome:
                return "Unlock sync, Apple Watch, and custom icons"
            case .sync:
                return "Sync your day across devices"
            case .appIcons:
                return "Unlock every app icon"
            case .settings:
                return "One unlock for all premium features"
            case .managePurchase:
                return "You're already on Pro"
            }
        }

        var subtitle: String {
            switch self {
            case .welcome:
                return "A single one-time upgrade keeps ClearDay in sync, unlocks the watch experience, and gives you every icon."
            case .sync:
                return "Use iCloud sync to keep tasks and app events matched across your devices."
            case .appIcons:
                return "Choose from the full ClearDay icon set whenever you want."
            case .settings:
                return "Pay once and keep premium features available across your devices."
            case .managePurchase:
                return "Sync, Apple Watch access, and custom app icons are already unlocked on this Apple ID."
            }
        }
    }

    let source: Source

    @EnvironmentObject private var premiumManager: PremiumManager
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            LinearGradient(
                colors: backgroundColors,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    topBar
                    headerBlock
                    featureStack
                    priceBlock
                    footerActions
                    legalLinks
                }
                .padding(.horizontal, 20)
                .padding(.top, 24)
                .padding(.bottom, 32)
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .task {
            await premiumManager.loadProductIfNeeded()
        }
    }

    private var topBar: some View {
        HStack {
            Spacer()

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.primary)
                    .frame(width: 34, height: 34)
                    .background(
                        Circle()
                            .fill(Color.white.opacity(colorScheme == .dark ? 0.1 : 0.62))
                    )
                    .glassEffect(.regular, in: .circle)
            }
            .buttonStyle(.plain)
        }
    }

    private var headerBlock: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(source.eyebrow.uppercased())
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(.secondary)

            Text(source.title)
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .foregroundStyle(.primary)

            Text(source.subtitle)
                .font(.system(size: 16, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var featureStack: some View {
        VStack(spacing: 12) {
            featureCard(
                systemImage: "arrow.triangle.2.circlepath.icloud",
                title: "iCloud sync",
                detail: "Keep app tasks and app-created events in sync across your devices."
            )
            featureCard(
                systemImage: "applewatch",
                title: "Apple Watch access",
                detail: "Unlock the watch app with your calendar and tasks on your wrist."
            )
            featureCard(
                systemImage: "app.badge",
                title: "Custom app icons",
                detail: "Switch between the full ClearDay icon collection whenever you like."
            )
        }
    }

    private func featureCard(systemImage: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 42, height: 42)
                .background(
                    Circle()
                        .fill(Color.white.opacity(colorScheme == .dark ? 0.1 : 0.65))
                )
                .glassEffect(.regular, in: .circle)

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                Text(detail)
                    .font(.system(size: 14, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 2)
    }

    private var priceBlock: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(premiumManager.isUnlocked ? "Unlocked" : "One-time unlock")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(.secondary)

            HStack(alignment: .lastTextBaseline, spacing: 8) {
                Text(premiumManager.isUnlocked ? "Premium active" : premiumManager.displayPrice)
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                if !premiumManager.isUnlocked {
                    Text("Pay once")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }

            Text(premiumManager.isUnlocked ? "Your unlock is already available on this Apple ID." : "No subscription. No trial. One payment unlocks these features permanently.")
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var footerActions: some View {
        VStack(spacing: 10) {
            Button {
                _Concurrency.Task {
                    let unlocked = await premiumManager.purchase()
                    if unlocked {
                        dismiss()
                    }
                }
            } label: {
                ZStack {
                    if premiumManager.isPurchasing {
                        ProgressView()
                            .progressViewStyle(.circular)
                            .tint(.white)
                    }
                    Text(primaryActionTitle)
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .opacity(premiumManager.isPurchasing ? 0 : 1)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 18)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity)
                .background(
                    Capsule(style: .continuous)
                        .fill(Color.blue.opacity(premiumManager.isUnlocked ? 0.55 : 0.92))
                )
                .glassEffect(.regular.tint(.blue.opacity(0.35)).interactive(), in: .capsule)
            }
            .buttonStyle(.plain)
            .disabled(primaryActionDisabled)

            Button {
                _Concurrency.Task {
                    let _ = await premiumManager.restorePurchases()
                }
            } label: {
                Text(premiumManager.isRestoring ? "Restoring…" : "Restore purchases")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .disabled(premiumManager.isRestoring)

            if let status = premiumManager.statusMessage {
                Text(status)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
            }

            if let error = premiumManager.errorMessage {
                Text(error)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
        }
    }

    private var legalLinks: some View {
        HStack {
            Link("Privacy Policy", destination: URL(string: "https://navy-mind-09d.notion.site/ClearDay-Privacy-Policy-32e2f7e24ebb805cb7aee6e1cdef3209?source=copy_link")!)
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)

            Spacer()

            Link("Terms of Use", destination: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
        }
        .padding(.top, 8)
    }

    private var primaryActionTitle: String {
        if premiumManager.isUnlocked {
            return "You're on Pro"
        }
        return "Unlock for \(premiumManager.displayPrice)"
    }

    private var primaryActionDisabled: Bool {
        premiumManager.isUnlocked || premiumManager.isPurchasing || premiumManager.product == nil
    }

    private var backgroundColors: [Color] {
        if colorScheme == .dark {
            return [
                Color(red: 0.08, green: 0.1, blue: 0.16),
                Color(red: 0.04, green: 0.06, blue: 0.12),
                Color(red: 0.02, green: 0.03, blue: 0.08)
            ]
        }
        return [
            Color(red: 0.93, green: 0.97, blue: 1.0),
            Color(red: 0.98, green: 0.99, blue: 1.0),
            Color(red: 0.9, green: 0.95, blue: 1.0)
        ]
    }
}

#Preview {
    PremiumPaywallView(source: .settings)
        .environmentObject(PremiumManager())
}
