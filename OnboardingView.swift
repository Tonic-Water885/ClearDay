import SwiftUI
import UserNotifications
import UIKit

struct OnboardingView: View {
    @Binding var isPresented: Bool
    @ObservedObject var calendarStore: CalendarEventStore
    @ObservedObject var remindersStore: RemindersStore

    @Environment(\.colorScheme) private var colorScheme

    @AppStorage("enabledCalendar") private var enabledCalendar = true
    @AppStorage("enabledTodos") private var enabledTodos = true
    @AppStorage("onboardingComplete") private var onboardingComplete = false
    @AppStorage("showOnboarding") private var showOnboarding = false

    @State private var stepIndex = 0
    private enum Step {
        case welcome
        case calendarFeature
        case todoFeature
        case focusFeature
        case notificationsPermission
        case calendarPermission
        case remindersPermission
        case finish
    }

    private var steps: [Step] {
        var list: [Step] = [.welcome, .calendarFeature, .todoFeature]
        if enabledTodos { list.append(.focusFeature) }
        list.append(.notificationsPermission)
        if enabledCalendar { list.append(.calendarPermission) }
        if enabledTodos { list.append(.remindersPermission) }
        list.append(.finish)
        return list
    }

    private var currentStep: Step {
        let clamped = min(max(stepIndex, 0), steps.count - 1)
        return steps[clamped]
    }

    var body: some View {
        let isDark = colorScheme == .dark
        ZStack {
            LinearGradient(
                colors: [
                    isDark ? Color(red: 0.08, green: 0.1, blue: 0.16) : Color(red: 0.92, green: 0.96, blue: 1.0),
                    isDark ? Color(red: 0.05, green: 0.06, blue: 0.12) : Color(red: 0.98, green: 0.99, blue: 1.0)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: 28) {
                Spacer(minLength: 24)

                TabView(selection: $stepIndex) {
                    ForEach(steps.indices, id: \.self) { index in
                        let step = steps[index]
                        ScrollView(showsIndicators: false) {
                            VStack(spacing: 16) {
                                headerIcon(for: step)
                                    .padding(.top, 16)
                                titleBlock(for: step)
                                contentBlock(for: step)
                            }
                            .frame(maxWidth: 520)
                            .padding(.horizontal, 28)
                        }
                        .tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))

                Spacer(minLength: 24)

                footerControls
            }
            .padding(.bottom, 28)
        }
        .onAppear {
            stepIndex = 0
            clampStepIndex()
        }
        .onChange(of: enabledTodos) { _, _ in
            clampStepIndex()
        }
        .onChange(of: enabledCalendar) { _, _ in
            clampStepIndex()
        }
    }

    private func headerIcon(for step: Step) -> some View {
        Group {
            switch step {
            case .welcome:
                appIconView
            case .calendarFeature, .calendarPermission:
                plainIcon(systemName: "calendar")
            case .todoFeature, .remindersPermission:
                plainIcon(systemName: "checkmark.circle.fill")
            case .focusFeature:
                plainIcon(systemName: "timer")
            case .notificationsPermission:
                plainIcon(systemName: "bell.fill")
            case .finish:
                plainIcon(systemName: "checkmark")
            }
        }
    }

    private func titleBlock(for step: Step) -> some View {
        VStack(spacing: 10) {
            Text(titleText(for: step))
                .font(.system(size: step == .welcome ? 32 : 28, weight: .semibold, design: .rounded))
                .multilineTextAlignment(.center)

            let subtitle = subtitleText(for: step)
            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: 16, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
    }

    @ViewBuilder
    private func contentBlock(for step: Step) -> some View {
        switch step {
        case .welcome:
            welcomeContent
        case .calendarFeature:
            calendarContent
        case .todoFeature:
            todoContent
        case .focusFeature:
            focusContent
        case .notificationsPermission:
            notificationsContent
        case .calendarPermission:
            calendarPermissionContent
        case .remindersPermission:
            remindersPermissionContent
        case .finish:
            finishContent
        }
    }

    private var footerControls: some View {
        VStack(spacing: 16) {
            if currentStep == .notificationsPermission {
                permissionButtons(
                    allowTitle: "Allow Notifications",
                    skipTitle: "Don't Allow",
                    onAllow: {
                        requestNotificationPermission()
                        advance()
                    },
                    onSkip: {
                        advance()
                    }
                )
            } else if currentStep == .calendarPermission {
                permissionButtons(
                    allowTitle: "Allow Calendar",
                    skipTitle: "Don't Allow",
                    onAllow: {
                        requestCalendarPermission()
                        advance()
                    },
                    onSkip: {
                        advance()
                    }
                )
            } else if currentStep == .remindersPermission {
                permissionButtons(
                    allowTitle: "Allow Reminders",
                    skipTitle: "Don't Allow",
                    onAllow: {
                        requestRemindersPermission()
                        advance()
                    },
                    onSkip: {
                        advance()
                    }
                )
            } else if currentStep == .finish {
                Button(action: finishOnboarding) {
                    Text("Finish")
                        .font(.system(size: 19, weight: .semibold, design: .rounded))
                        .frame(maxWidth: 360)
                        .padding(.vertical, 16)
                        .background(
                            Capsule()
                                .fill(Color.blue)
                        )
                        .foregroundColor(.white)
                        .glassEffect(.regular, in: .capsule)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 48)
            } else {
                if currentStep == .calendarFeature {
                    Toggle("Turn Calendar On", isOn: featureToggleBinding(for: .calendar))
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .tint(Color.blue)
                        .padding(.horizontal, 32)
                } else if currentStep == .todoFeature {
                    Toggle("Turn To-do List On", isOn: featureToggleBinding(for: .todos))
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .tint(Color.blue)
                        .padding(.horizontal, 32)
                }

                Button(action: {
                    advance()
                }) {
                    Text("Next")
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(
                            Capsule()
                                .fill(Color.blue)
                        )
                        .foregroundColor(.white)
                        .glassEffect(.regular, in: .capsule)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 32)
            }

            if stepIndex > 0 {
                Button(action: goBack) {
                    Text("Back")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .frame(maxWidth: 180)
                        .padding(.vertical, 10)
                        .background(
                            Capsule()
                                .fill(colorScheme == .dark ? Color.white.opacity(0.12) : Color.white.opacity(0.85))
                        )
                        .foregroundStyle(colorScheme == .dark ? Color.white : Color.blue)
                        .glassEffect(.regular, in: .capsule)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var welcomeContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("ClearDay helps you see today clearly - your calendar, tasks, and focus in one place.")
                .font(.system(size: 18, weight: .medium, design: .rounded))
                .multilineTextAlignment(.leading)

            bulletList([
                "Plan your day with a timeline that feels calm and clear.",
                "Capture tasks fast and keep priorities visible.",
                "Focus sessions keep momentum without clutter.",
                "Switch modes quickly with the bottom-left button."
            ])
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var calendarContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            bulletList([
                "Sync your calendars to populate the timeline.",
                "Add events quickly and see what's next.",
                "Tap an event card to view details and notes.",
                "Long-press the bottom-left button to open the menu."
            ])
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var todoContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            bulletList([
                "Add tasks in seconds and set priorities.",
                "Get suggestions for overdue or older tasks.",
                "Set due dates and move items between lists.",
                "Focus a task from the three-dot menu."
            ])
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var focusContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            bulletList([
                "Open a task's three-dot menu and tap Focus.",
                "Pick a duration and start your session.",
                "Stay in the zone with a clear timer view.",
                "Mark the task done when you finish."
            ])
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var notificationsContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            bulletList([
                "Upcoming event reminders right on time.",
                "Overdue task nudges when needed.",
                "Focus timer finished alerts.",
                "You can change this anytime in Settings."
            ])
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var calendarPermissionContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            bulletList([
                "Connect calendars to fill the timeline.",
                "Choose which calendars appear.",
                "You can change selections later."
            ])
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var remindersPermissionContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            bulletList([
                "Pull in reminders into your to-do view.",
                "Auto-map them into priorities.",
                "You can change selections later."
            ])
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var finishContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            bulletList([
                "You're ready to plan, prioritize, and focus.",
                "Update these choices anytime in Settings."
            ])
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func titleText(for step: Step) -> String {
        switch step {
        case .welcome:
            return "Welcome to ClearDay"
        case .calendarFeature:
            return "Your Calendar"
        case .todoFeature:
            return "Your To-do List"
        case .focusFeature:
            return "Focus Timer"
        case .notificationsPermission:
            return "Stay in the Loop"
        case .calendarPermission:
            return "Connect Calendar"
        case .remindersPermission:
            return "Connect Reminders"
        case .finish:
            return "All Set"
        }
    }

    private func subtitleText(for step: Step) -> String {
        switch step {
        case .welcome:
            return "A short setup to make ClearDay feel like yours."
        case .calendarFeature, .todoFeature, .focusFeature:
            return "Choose what to enable."
        case .notificationsPermission, .calendarPermission, .remindersPermission:
            return "You can change this later."
        case .finish:
            return "Let's get started."
        }
    }

    private func plainIcon(systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 42, weight: .semibold))
            .foregroundStyle(Color.blue)
    }

    private var appIconView: some View {
        let image = UIImage(named: "Blue ClearDay Icon Export") ?? UIImage(systemName: "app.fill")
        return Image(uiImage: image ?? UIImage())
            .resizable()
            .scaledToFit()
            .frame(width: 124, height: 124)
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .stroke(Color.white.opacity(colorScheme == .dark ? 0.2 : 0.6), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.14), radius: 16, y: 10)
    }

    private func permissionButtons(
        allowTitle: String,
        skipTitle: String,
        onAllow: @escaping () -> Void,
        onSkip: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 12) {
            Button(action: onSkip) {
                Text(skipTitle)
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(
                        Capsule()
                            .fill(colorScheme == .dark ? Color.white.opacity(0.12) : Color.white)
                            .overlay(Capsule().stroke(Color.white.opacity(colorScheme == .dark ? 0.3 : 0.6), lineWidth: 1))
                    )
                    .foregroundStyle(colorScheme == .dark ? Color.white : Color.blue)
                    .glassEffect(.regular, in: .capsule)
            }
            .buttonStyle(.plain)

            Button(action: onAllow) {
                Text(allowTitle)
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(
                        Capsule()
                            .fill(Color.blue)
                    )
                    .foregroundColor(.white)
                    .glassEffect(.regular, in: .capsule)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 24)
    }

    private func advance() {
        withAnimation(.easeInOut(duration: 0.3)) {
            stepIndex = min(stepIndex + 1, steps.count - 1)
        }
    }

    private func goBack() {
        withAnimation(.easeInOut(duration: 0.3)) {
            stepIndex = max(stepIndex - 1, 0)
        }
    }

    private func clampStepIndex() {
        if stepIndex >= steps.count {
            stepIndex = max(steps.count - 1, 0)
        }
    }

    private func finishOnboarding() {
        onboardingComplete = true
        showOnboarding = false
        isPresented = false
    }

    private func bulletList(_ items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(items, id: \.self) { item in
                Text("- \(item)")
                    .font(.system(size: 17, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
            }
        }
    }

    private enum FeatureToggle {
        case calendar
        case todos
    }

    private func featureToggleBinding(for feature: FeatureToggle) -> Binding<Bool> {
        Binding(
            get: {
                switch feature {
                case .calendar:
                    return enabledCalendar
                case .todos:
                    return enabledTodos
                }
            },
            set: { newValue in
                let enabledCount = [enabledCalendar, enabledTodos].filter { $0 }.count
                if !newValue && enabledCount <= 1 { return }
                switch feature {
                case .calendar:
                    enabledCalendar = newValue
                case .todos:
                    enabledTodos = newValue
                }
            }
        )
    }

    private func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in
        }
    }

    private func requestCalendarPermission() {
        _Concurrency.Task { await calendarStore.requestAccessIfNeeded() }
    }

    private func requestRemindersPermission() {
        _Concurrency.Task { await remindersStore.requestAccessIfNeeded() }
    }
}
