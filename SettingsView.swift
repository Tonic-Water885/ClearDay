import SwiftUI
import UIKit
import Combine

enum ThemeSelection: String, CaseIterable {
    case system
    case light
    case dark

    var title: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
}

enum BottomBarStyleSelection: String, CaseIterable {
    case `default` = "default"
    case compact

    var title: String {
        switch self {
        case .default: return "Default"
        case .compact: return "Compact"
        }
    }
}

struct SettingsView: View {
    @ObservedObject var calendarStore: CalendarEventStore
    @ObservedObject var remindersStore: RemindersStore
    @ObservedObject var taskStore: TaskStore
    @ObservedObject var localEventStore: LocalEventStore
    @ObservedObject var cloudSync: CloudSyncManager
    @Binding var enabledCalendar: Bool
    @Binding var enabledTodos: Bool
    @Binding var themeSelection: String
    @Binding var bottomBarStyle: String
    let onClose: () -> Void
    let onShowOnboarding: () -> Void
    let onShowUpdateNotes: () -> Void
    let onResetAllData: () -> Void

    @EnvironmentObject private var premiumManager: PremiumManager
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("notificationsEnabled") private var notificationsEnabled = true
    @AppStorage("notificationFocusEnd") private var notificationFocusEnd = true
    @AppStorage("notificationDailySummary") private var notificationDailySummary = false
    @AppStorage("notificationEventAlerts") private var notificationEventAlerts = true
    @AppStorage("notificationTaskAlerts") private var notificationTaskAlerts = true
    @AppStorage("hapticsEnabled") private var hapticsEnabled = true
    @AppStorage("hideNoPlansHours") private var hideNoPlansHours = false
    @AppStorage("showOnboarding") private var showOnboarding = false
    @AppStorage("onboardingComplete") private var onboardingComplete = false
    @AppStorage("syncEnabled") private var syncEnabled = false
    @AppStorage("syncTasksEnabled") private var syncTasksEnabled = true
    @AppStorage("syncEventsEnabled") private var syncEventsEnabled = true
    @AppStorage("appleCalendarEnabled") private var appleCalendarEnabled = true
    @AppStorage("appleRemindersEnabled") private var appleRemindersEnabled = true
    @StateObject private var appIconModel = AppIconModel()
    @State private var savedCalendarSelection: Set<String> = []
    @State private var savedReminderSelection: Set<String> = []
    @State private var showingAddCustomCalendar = false
    @State private var newCalendarName = ""
    @State private var newCalendarColor = Color.blue
    @State private var newCalendarColorIndex = 0
    @State private var showingPremiumPaywall = false
    @State private var premiumPaywallSource: PremiumPaywallView.Source = .settings
    @State private var pendingPremiumIcon: AppIcon? = nil
    @State private var showingResetAllDataAlert = false

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                rootSettingsContent
                .padding(20)
                .padding(.bottom, 20)
            }
            .background(settingsBackground.ignoresSafeArea())
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { settingsToolbar }
        }
        .task {
            guard onboardingComplete else { return }
            await calendarStore.requestAccessIfNeeded()
            await remindersStore.requestAccessIfNeeded()
        }
        .onAppear {
            appIconModel.refresh()
            calendarStore.setIntegrationEnabled(appleCalendarEnabled)
            remindersStore.setIntegrationEnabled(appleRemindersEnabled)
            enforcePremiumAccess(isUnlocked: premiumManager.isUnlocked)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            appIconModel.refresh()
        }
        .onChange(of: notificationsEnabled) { _, newValue in
            if !newValue {
                notificationFocusEnd = false
                notificationEventAlerts = false
                notificationTaskAlerts = false
                notificationDailySummary = false
            }
        }
        .onChange(of: syncEnabled) { _, _ in
            cloudSync.syncIfNeeded()
        }
        .onChange(of: syncTasksEnabled) { _, _ in
            cloudSync.syncIfNeeded()
        }
        .onChange(of: syncEventsEnabled) { _, _ in
            cloudSync.syncIfNeeded()
        }
        .onChange(of: appleCalendarEnabled) { _, newValue in
            handleAppleCalendarToggle(newValue)
        }
        .onChange(of: appleRemindersEnabled) { _, newValue in
            handleAppleRemindersToggle(newValue)
        }
        .onChange(of: premiumManager.isUnlocked) { _, newValue in
            handlePremiumUnlockedChange(newValue)
        }
        .sheet(isPresented: $showingAddCustomCalendar) {
            NewCalendarSheet(
                name: $newCalendarName,
                selectedIndex: $newCalendarColorIndex,
                colors: [.blue, .teal, .green, .mint, .yellow, .orange, .red, .pink, .purple]
            ) { calendarName, color in
                _ = calendarStore.addCustomCalendar(name: calendarName, color: color)
                newCalendarName = ""
                newCalendarColor = .blue
                newCalendarColorIndex = 0
                showingAddCustomCalendar = false
            }
        }
        .sheet(isPresented: $showingPremiumPaywall) {
            PremiumPaywallView(source: premiumPaywallSource)
                .environmentObject(premiumManager)
        }
        .alert("Reset all data?", isPresented: $showingResetAllDataAlert) {
            Button("Cancel", role: .cancel) {}
            Button("Reset", role: .destructive, action: onResetAllData)
        } message: {
            Text("This removes your app tasks, app-created events, settings, and onboarding progress. Your Pro purchase stays unlocked.")
        }
    }

    private var rootSettingsContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            settingsLinkCard(title: "Appearance", systemImage: "paintpalette", destination: appearancePageView)
            settingsLinkCard(title: "Notifications", systemImage: "bell.fill", destination: notificationsPageView)
            settingsLinkCard(title: "Sync", systemImage: "icloud", destination: syncPageView)
            settingsLinkCard(title: "Calendar", systemImage: "calendar.badge.plus", destination: calendarPageView)
            settingsLinkCard(title: "Integrations", systemImage: "square.stack.3d.up", destination: integrationsPageView)

            settingsCard {
                Button(action: {
                    showOnboarding = true
                    onShowOnboarding()
                }) {
                    settingsNavigationRow("Show onboarding", systemImage: "hand.wave.fill", showsChevron: false)
                }
                .buttonStyle(.plain)
            }

            settingsCard {
                Button(action: { showingResetAllDataAlert = true }) {
                    settingsNavigationRow("Reset all data", systemImage: "trash", showsChevron: false)
                }
                .buttonStyle(.plain)
            }

            settingsCard(fillColor: premiumCardFillColor, strokeColor: premiumCardStrokeColor) {
                Button(action: {
                    premiumPaywallSource = premiumManager.isUnlocked ? .managePurchase : .settings
                    showingPremiumPaywall = true
                }) {
                    settingsNavigationRow(
                        premiumActionTitle,
                        systemImage: premiumActionIcon,
                        showsChevron: false
                    )
                }
                .buttonStyle(.plain)
            }

            #if DEBUG
            settingsCard(
                fillColor: Color.orange.opacity(colorScheme == .dark ? 0.18 : 0.14),
                strokeColor: Color.orange.opacity(0.35)
            ) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Testing")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(.secondary)

                    Button(action: addSampleData) {
                        settingsNavigationRow("Add test data", systemImage: "tray.and.arrow.down.fill", showsChevron: false)
                    }
                    .buttonStyle(.plain)

                    settingsDivider()

                    Button(action: unlockProForTesting) {
                        settingsNavigationRow("Upgrade to Pro", systemImage: "star.fill", showsChevron: false)
                    }
                    .buttonStyle(.plain)

                    settingsDivider()

                    Button(action: onShowUpdateNotes) {
                        settingsNavigationRow("Show update sheet", systemImage: "sparkles.rectangle.stack.fill", showsChevron: false)
                    }
                    .buttonStyle(.plain)
                }
            }
            #endif
        }
    }

    private var premiumCardFillColor: Color {
        premiumManager.isUnlocked
            ? Color.green.opacity(0.18)
            : Color.blue.opacity(colorScheme == .dark ? 0.22 : 0.18)
    }

    private var premiumCardStrokeColor: Color {
        premiumManager.isUnlocked ? Color.green.opacity(0.45) : Color.blue.opacity(0.42)
    }

    private var premiumActionTitle: String {
        premiumManager.isUnlocked ? "Manage Purchase" : "Upgrade"
    }

    private var premiumActionIcon: String {
        premiumManager.isUnlocked ? "checkmark.seal.fill" : "sparkles"
    }

    private func handleAppleCalendarToggle(_ newValue: Bool) {
        calendarStore.setIntegrationEnabled(newValue)
        if newValue {
            if !savedCalendarSelection.isEmpty {
                calendarStore.selectedCalendarIDs = savedCalendarSelection
            } else if !calendarStore.calendarOptions.isEmpty {
                calendarStore.selectedCalendarIDs = Set(calendarStore.calendarOptions.map(\.id))
            }
        } else {
            savedCalendarSelection = calendarStore.selectedCalendarIDs
            calendarStore.selectedCalendarIDs = []
        }
    }

    private func handleAppleRemindersToggle(_ newValue: Bool) {
        remindersStore.setIntegrationEnabled(newValue)
        if newValue {
            if !savedReminderSelection.isEmpty {
                remindersStore.selectedReminderListIDs = savedReminderSelection
            } else if !remindersStore.reminderOptions.isEmpty {
                remindersStore.selectedReminderListIDs = Set(remindersStore.reminderOptions.map(\.id))
            }
        } else {
            savedReminderSelection = remindersStore.selectedReminderListIDs
            remindersStore.selectedReminderListIDs = []
            taskStore.updateReminderTasks([:])
        }
    }

    private func handlePremiumUnlockedChange(_ newValue: Bool) {
        if newValue {
            showingPremiumPaywall = false
        }
        enforcePremiumAccess(isUnlocked: newValue)
    }

    @ToolbarContentBuilder
    private var settingsToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
    }

    private func settingsLinkCard(title: String, systemImage: String, destination: AnyView) -> some View {
        settingsCard {
            NavigationLink(destination: destination) {
                settingsNavigationRow(title, systemImage: systemImage)
            }
            .buttonStyle(.plain)
        }
    }

    private var appearancePageView: AnyView { AnyView(appearancePage) }
    private var notificationsPageView: AnyView { AnyView(notificationsPage) }
    private var syncPageView: AnyView { AnyView(syncPage) }
    private var calendarPageView: AnyView { AnyView(calendarPage) }
    private var integrationsPageView: AnyView { AnyView(integrationsPage) }

    private var screensPage: some View {
        settingsPage(
            title: "Screens",
            subtitle: "Choose which main screens stay available in the app."
        ) {
            settingsCard {
                screenToggleRow("Calendar", systemImage: "calendar", isOn: $enabledCalendar)
                settingsDivider()
                screenToggleRow("To-do List", systemImage: "checkmark.circle", isOn: $enabledTodos)
            }
        }
    }

    private var notificationsPage: some View {
        settingsPage(
            title: "Notifications",
            subtitle: "Control the alerts ClearDay can send you."
        ) {
            settingsCard {
                settingsToggle("Enable Notifications", isOn: $notificationsEnabled, systemImage: "bell.fill")
                settingsDivider()
                settingsToggle("Focus timer finished", isOn: $notificationFocusEnd, systemImage: "timer")
                    .disabled(!notificationsEnabled)
                settingsDivider()
                settingsToggle("Event alerts", isOn: $notificationEventAlerts, systemImage: "calendar")
                    .disabled(!notificationsEnabled)
                settingsDivider()
                settingsToggle("Task reminders", isOn: $notificationTaskAlerts, systemImage: "checkmark.circle")
                    .disabled(!notificationsEnabled)
                settingsDivider()
                settingsToggle("Daily summary", isOn: $notificationDailySummary, systemImage: "sun.max.fill")
                    .disabled(!notificationsEnabled)
            }
        }
    }

    private var syncPage: some View {
        settingsPage(
            title: "Sync",
            subtitle: "Sync tasks and app-created events across your devices with iCloud."
        ) {
            settingsCard {
                settingsToggle("Enable iCloud Sync", isOn: premiumSyncBinding, systemImage: "icloud")
                settingsDivider()
                settingsToggle("Sync Tasks", isOn: $syncTasksEnabled, systemImage: "checkmark.circle")
                    .disabled(!syncEnabled)
                settingsDivider()
                settingsToggle("Sync App Events", isOn: $syncEventsEnabled, systemImage: "calendar")
                    .disabled(!syncEnabled)
            }

            settingsCard {
                HStack(spacing: 10) {
                    Image(systemName: cloudSync.isSyncing ? "arrow.triangle.2.circlepath.circle.fill" : "icloud")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(syncStatusColor)
                        .frame(width: 24)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(syncStatusText)
                            .font(.system(size: 15, weight: .semibold, design: .rounded))

                        Text("Apple Calendar and Reminders stay on each device.")
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                    }

                    Spacer()
                }

                if syncEnabled {
                    settingsDivider()

                    Button(action: { cloudSync.syncNow() }) {
                        HStack(spacing: 10) {
                            if cloudSync.isSyncing {
                                ProgressView()
                                    .progressViewStyle(.circular)
                                    .scaleEffect(0.8)
                                    .tint(.white)
                                    .frame(width: 24)
                            } else {
                                Image(systemName: "arrow.triangle.2.circlepath")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 24)
                            }

                            Text(cloudSync.isSyncing ? "Syncing" : "Sync now")
                                .font(.system(size: 15, weight: .semibold, design: .rounded))
                                .foregroundColor(.white)

                            Spacer()
                        }
                        .padding(.vertical, 10)
                        .padding(.horizontal, 12)
                        .background(
                            Capsule(style: .continuous)
                                .fill(Color.blue.opacity(0.9))
                        )
                        .glassEffect(.regular, in: .capsule)
                    }
                    .buttonStyle(.plain)
                    .disabled(cloudSync.isSyncing)

                    if let summary = cloudSync.lastSyncSummary {
                        settingsDivider()
                        Text(summary)
                            .font(.system(size: 13, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                    }

                    if let phase = cloudSync.lastSyncPhase, cloudSync.isSyncing || cloudSync.lastSyncError != nil {
                        settingsDivider()
                        HStack(spacing: 10) {
                            Image(systemName: "waveform.path.ecg")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 24)
                            Text("Current phase: \(phase)")
                                .font(.system(size: 13, weight: .medium, design: .rounded))
                                .foregroundStyle(.secondary)
                            Spacer()
                        }
                    }

                    if let error = cloudSync.lastSyncError {
                        settingsDivider()
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 10) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(.orange)
                                    .frame(width: 24)
                                Text("Last sync error")
                                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                                    .foregroundStyle(.secondary)
                                Spacer()
                            }

                            Text(error)
                                .font(.system(size: 12, weight: .medium, design: .rounded))
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                    }

                    #if DEBUG
                    settingsDivider()

                    Button(action: { cloudSync.seedDevelopmentSchema() }) {
                        HStack(spacing: 10) {
                            Image(systemName: "hammer.fill")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 24)
                            Text("Seed Dev Schema")
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                                .foregroundColor(.white)
                            Spacer()
                        }
                        .padding(.vertical, 8)
                        .padding(.horizontal, 12)
                        .background(
                            Capsule(style: .continuous)
                                .fill(Color.blue.opacity(0.7))
                        )
                        .glassEffect(.regular, in: .capsule)
                    }
                    .buttonStyle(.plain)
                    .disabled(cloudSync.isSyncing)
                    #endif
                }
            }
        }
    }

    private var calendarPage: some View {
        settingsPage(
            title: "Calendar",
            subtitle: "Manage the custom calendars you add inside ClearDay."
        ) {
            settingsCard {
                if calendarStore.customCalendarOptions.isEmpty {
                    Text("No custom calendars yet")
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 4)
                } else {
                    ForEach(Array(calendarStore.customCalendarOptions.enumerated()), id: \.element.id) { index, option in
                        customCalendarRow(option)
                        if index < calendarStore.customCalendarOptions.count - 1 {
                            settingsDivider()
                        }
                    }
                }

                if !calendarStore.customCalendarOptions.isEmpty {
                    settingsDivider()
                }

                Button(action: { showingAddCustomCalendar = true }) {
                    HStack(spacing: 10) {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.primary)
                            .frame(width: 24)
                        Text("Add calendar")
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                        Spacer()
                    }
                    .padding(.vertical, 6)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var appleCalendarPage: some View {
        settingsPage(
            title: "Apple Calendar",
            subtitle: "Choose which Apple Calendar sources appear in ClearDay."
        ) {
            settingsCard {
                settingsToggle("Enable Apple Calendar", isOn: $appleCalendarEnabled, systemImage: "calendar")

                if appleCalendarEnabled {
                    if !calendarStore.calendarOptions.isEmpty {
                        settingsDivider()
                    }

                    if calendarStore.calendarOptions.isEmpty {
                        Text("No calendars available")
                            .font(.system(size: 14, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 4)
                    } else {
                        ForEach(Array(calendarStore.calendarOptions.enumerated()), id: \.element.id) { index, option in
                            calendarRow(option)
                            if index < calendarStore.calendarOptions.count - 1 {
                                settingsDivider()
                            }
                        }
                    }
                }
            }
        }
    }

    private var appleRemindersPage: some View {
        settingsPage(
            title: "Apple Reminders",
            subtitle: "Choose which Apple Reminders lists feed into your tasks."
        ) {
            settingsCard {
                settingsToggle("Enable Apple Reminders", isOn: $appleRemindersEnabled, systemImage: "checkmark.circle")

                if appleRemindersEnabled {
                    if !remindersStore.reminderOptions.isEmpty {
                        settingsDivider()
                    }

                    if remindersStore.reminderOptions.isEmpty {
                        Text("No reminder lists available")
                            .font(.system(size: 14, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 4)
                    } else {
                        ForEach(Array(remindersStore.reminderOptions.enumerated()), id: \.element.id) { index, option in
                            reminderRow(option)
                            if index < remindersStore.reminderOptions.count - 1 {
                                settingsDivider()
                            }
                        }
                    }
                }
            }
        }
    }

    private var appIconPage: some View {
        settingsPage(
            title: "App Icon",
            subtitle: "Choose the icon variant used on your Home Screen."
        ) {
            settingsCard {
                AppIconChooser(
                    model: appIconModel,
                    isPremiumUnlocked: premiumManager.isUnlocked,
                    onLockedSelection: { icon in
                        pendingPremiumIcon = icon
                        premiumPaywallSource = .appIcons
                        showingPremiumPaywall = true
                    }
                )
            }
        }
    }

    private var appearancePage: some View {
        settingsPage(
            title: "Appearance",
            subtitle: "Adjust the visual style, bottom bar, screens, and app icon."
        ) {
            settingsCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Theme")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)

                    Picker("Theme", selection: themeSelectionBinding) {
                        ForEach(ThemeSelection.allCases, id: \.self) { selection in
                            Text(selection.title).tag(selection)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                settingsDivider()

                VStack(alignment: .leading, spacing: 10) {
                    Text("Bottom bar")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)

                    Picker("Bottom bar", selection: bottomBarStyleBinding) {
                        ForEach(BottomBarStyleSelection.allCases, id: \.self) { selection in
                            Text(selection.title).tag(selection)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                settingsDivider()

                settingsToggle("Haptics", isOn: $hapticsEnabled, systemImage: "waveform")

                settingsDivider()

                settingsToggle("Hide empty hours", isOn: $hideNoPlansHours, systemImage: "eye.slash")
            }

            settingsCard {
                Text("Screens")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)

                settingsDivider()

                screenToggleRow("Calendar", systemImage: "calendar", isOn: $enabledCalendar)
                settingsDivider()
                screenToggleRow("To-do List", systemImage: "checkmark.circle", isOn: $enabledTodos)
            }

            settingsCard {
                Text("App Icon")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)

                settingsDivider()

                AppIconChooser(
                    model: appIconModel,
                    isPremiumUnlocked: premiumManager.isUnlocked,
                    onLockedSelection: { icon in
                        pendingPremiumIcon = icon
                        premiumPaywallSource = .appIcons
                        showingPremiumPaywall = true
                    }
                )
            }
        }
    }

    private var integrationsPage: some View {
        settingsPage(
            title: "Integrations",
            subtitle: "Manage Apple Calendar and Apple Reminders together."
        ) {
            settingsCard {
                Text("Apple Calendar")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)

                settingsDivider()

                settingsToggle("Enable Apple Calendar", isOn: $appleCalendarEnabled, systemImage: "calendar")

                if appleCalendarEnabled {
                    if !calendarStore.calendarOptions.isEmpty {
                        settingsDivider()
                    }

                    if calendarStore.calendarOptions.isEmpty {
                        Text("No calendars available")
                            .font(.system(size: 14, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 4)
                    } else {
                        ForEach(Array(calendarStore.calendarOptions.enumerated()), id: \.element.id) { index, option in
                            calendarRow(option)
                            if index < calendarStore.calendarOptions.count - 1 {
                                settingsDivider()
                            }
                        }
                    }
                }
            }

            settingsCard {
                Text("Apple Reminders")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)

                settingsDivider()

                settingsToggle("Enable Apple Reminders", isOn: $appleRemindersEnabled, systemImage: "checkmark.circle")

                if appleRemindersEnabled {
                    if !remindersStore.reminderOptions.isEmpty {
                        settingsDivider()
                    }

                    if remindersStore.reminderOptions.isEmpty {
                        Text("No reminder lists available")
                            .font(.system(size: 14, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 4)
                    } else {
                        ForEach(Array(remindersStore.reminderOptions.enumerated()), id: \.element.id) { index, option in
                            reminderRow(option)
                            if index < remindersStore.reminderOptions.count - 1 {
                                settingsDivider()
                            }
                        }
                    }
                }
            }
        }
    }

    private func settingsPage<Content: View>(
        title: String,
        subtitle: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                Text(subtitle)
                    .font(.system(size: 14, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)

                content()
            }
            .padding(20)
            .padding(.bottom, 20)
        }
        .background(settingsBackground.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var settingsBackground: Color {
        Color(.systemGroupedBackground)
    }

    private var syncStatusText: String {
        if cloudSync.isSyncing { return "Syncing…" }
        if syncEnabled == false { return "Sync off" }
        if cloudSync.lastAccountStatus == "No account" { return "Offline" }
        if cloudSync.hasPendingChanges { return "Needs upload" }
        if cloudSync.lastSyncError != nil { return "Offline" }
        return "Connected"
    }

    private var syncStatusColor: Color {
        if cloudSync.isSyncing { return .orange }
        if syncEnabled == false { return .secondary }
        if cloudSync.lastAccountStatus == "No account" { return .red }
        if cloudSync.hasPendingChanges { return .orange }
        if cloudSync.lastSyncError != nil { return .red }
        return .green
    }

    private var themeSelectionBinding: Binding<ThemeSelection> {
        Binding<ThemeSelection>(
            get: { ThemeSelection(rawValue: themeSelection) ?? .system },
            set: { themeSelection = $0.rawValue }
        )
    }

    private var bottomBarStyleBinding: Binding<BottomBarStyleSelection> {
        Binding<BottomBarStyleSelection>(
            get: { BottomBarStyleSelection(rawValue: bottomBarStyle) ?? .default },
            set: { bottomBarStyle = $0.rawValue }
        )
    }

    private func settingsCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        settingsCard(
            fillColor: Color.white.opacity(colorScheme == .dark ? 0.08 : 0.78),
            strokeColor: Color.white.opacity(colorScheme == .dark ? 0.08 : 0.45),
            content: content
        )
    }

    private func settingsCard<Content: View>(
        fillColor: Color,
        strokeColor: Color,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(fillColor)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(strokeColor, lineWidth: 1)
        )
    }

    private func settingsDivider() -> some View {
        Divider()
            .overlay(Color.white.opacity(colorScheme == .dark ? 0.08 : 0.45))
    }

    private func addSampleData() {
        taskStore.loadSampleTasks()
        localEventStore.loadSampleEvents()
        cloudSync.syncIfNeeded()
    }

    #if DEBUG
    private func unlockProForTesting() {
        premiumManager.unlockForTesting()
        enforcePremiumAccess(isUnlocked: true)
    }
    #endif

    private func settingsToggle(_ title: String, isOn: Binding<Bool>, systemImage: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 24)

            Text(title)
                .font(.system(size: 15, weight: .semibold, design: .rounded))

            Spacer()

            Toggle("", isOn: isOn)
                .labelsHidden()
        }
        .padding(.vertical, 6)
    }

    private func settingsNavigationRow(_ title: String, systemImage: String, showsChevron: Bool = true) -> some View {
        HStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 24)

            Text(title)
                .font(.system(size: 15, weight: .semibold, design: .rounded))

            Spacer()

            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }

    private func screenToggleRow(_ title: String, systemImage: String, isOn: Binding<Bool>) -> some View {
        let binding = Binding<Bool>(
            get: { isOn.wrappedValue },
            set: { newValue in
                let enabledCount = [enabledCalendar, enabledTodos].filter { $0 }.count
                if !newValue && enabledCount <= 1 {
                    return
                }
                isOn.wrappedValue = newValue
            }
        )

        return HStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 24)

            Text(title)
                .font(.system(size: 15, weight: .semibold, design: .rounded))

            Spacer()

            Toggle("", isOn: binding)
                .labelsHidden()
        }
        .padding(.vertical, 6)
    }

    private func calendarRow(_ option: CalendarOption) -> some View {
        let isOn = calendarStore.selectedCalendarIDs.contains(option.id)
        let binding = Binding<Bool>(
            get: { isOn },
            set: { newValue in
                calendarStore.setSelectedCalendar(option.id, isOn: newValue)
            }
        )

        return HStack(spacing: 10) {
            Circle()
                .fill(option.color)
                .frame(width: 10, height: 10)

            Text(option.title)
                .font(.system(size: 15, weight: .semibold, design: .rounded))

            Spacer()

            Toggle("", isOn: binding)
                .labelsHidden()
        }
        .padding(.vertical, 6)
    }

    private func reminderRow(_ option: ReminderOption) -> some View {
        let isOn = remindersStore.selectedReminderListIDs.contains(option.id)
        let binding = Binding<Bool>(
            get: { isOn },
            set: { newValue in
                remindersStore.setSelectedList(option.id, isOn: newValue)
            }
        )

        return HStack(spacing: 10) {
            Circle()
                .fill(option.color)
                .frame(width: 10, height: 10)

            Text(option.title)
                .font(.system(size: 15, weight: .semibold, design: .rounded))

            Spacer()

            Toggle("", isOn: binding)
                .labelsHidden()
        }
        .padding(.vertical, 6)
    }

    private func customCalendarRow(_ option: CalendarOption) -> some View {
        HStack(spacing: 10) {
            Circle()
                .fill(option.color)
                .frame(width: 10, height: 10)

            Text(option.title)
                .font(.system(size: 15, weight: .semibold, design: .rounded))

            Spacer()

            Button(action: { calendarStore.deleteCustomCalendar(id: option.id) }) {
                Image(systemName: "trash")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 6)
    }

    private var premiumSyncBinding: Binding<Bool> {
        Binding(
            get: { premiumManager.isUnlocked && syncEnabled },
            set: { newValue in
                if newValue && !premiumManager.isUnlocked {
                    premiumPaywallSource = .sync
                    showingPremiumPaywall = true
                    syncEnabled = false
                    return
                }
                syncEnabled = newValue
            }
        )
    }

    private func enforcePremiumAccess(isUnlocked: Bool) {
        if !isUnlocked {
            syncEnabled = false
            pendingPremiumIcon = nil
            if appIconModel.appIcon != .primary {
                appIconModel.setAlternateAppIcon(.primary)
            }
            return
        }

        if let pendingPremiumIcon {
            appIconModel.setAlternateAppIcon(pendingPremiumIcon)
            self.pendingPremiumIcon = nil
        }
    }

}

private struct AddCustomCalendarSheet: View {
    @Binding var name: String
    @Binding var color: Color
    let onSave: () -> Void

    @State private var useCustomColor = false
    @State private var selectedIndex = 0

    private var presetColors: [Color] {
        [.blue, .teal, .green, .yellow, .orange, .red, .pink, .purple]
    }

    var body: some View {
        VStack(spacing: 14) {
            Text("New calendar")
                .font(.system(size: 18, weight: .semibold, design: .rounded))

            TextField("Calendar name", text: $name)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(
                    Capsule()
                        .fill(Color.white.opacity(0.6))
                )
                .padding(.horizontal, 16)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
                ForEach(presetColors.indices, id: \.self) { index in
                    let swatch = presetColors[index]
                    Button(action: {
                        selectedIndex = index
                        color = swatch
                        useCustomColor = false
                    }) {
                        Circle()
                            .fill(swatch)
                            .frame(width: 28, height: 28)
                            .overlay(
                                Circle()
                                    .stroke(Color.white.opacity(selectedIndex == index && !useCustomColor ? 0.9 : 0.2), lineWidth: selectedIndex == index && !useCustomColor ? 2 : 1)
                            )
                    }
                    .buttonStyle(.plain)
                }

                ColorPicker("", selection: $color, supportsOpacity: false)
                    .labelsHidden()
                    .onChange(of: color) { _, _ in
                        useCustomColor = true
                    }
                    .background(
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [.red, .orange, .yellow, .green, .blue, .purple],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 28, height: 28)
                    )
                    .clipShape(Circle())
                    .overlay(
                        Circle()
                            .stroke(Color.white.opacity(useCustomColor ? 0.9 : 0.2), lineWidth: useCustomColor ? 2 : 1)
                    )
                    .frame(width: 28, height: 28)
            }
            .padding(.horizontal, 16)

            Button(action: onSave) {
                Text("Save")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.blue.opacity(0.9))
                    )
                    .foregroundColor(.white)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16)

            Spacer(minLength: 0)
        }
        .padding(.top, 16)
        .background(.ultraThinMaterial)
        .presentationDetents([.medium])
        .presentationDragIndicator(.hidden)
    }
}

@MainActor
final class AppIconModel: ObservableObject {
    nonisolated static let storageKey = "selectedAppIconRawValue"

    @Published var appIcon: AppIcon = .primary
    @Published var errorMessage: String? = nil

    func refresh() {
        let iconName = UIApplication.shared.alternateIconName
        if let iconName, let icon = AppIcon(rawValue: iconName) {
            appIcon = icon
        } else {
            appIcon = .primary
        }
        UserDefaults.standard.set(appIcon.rawValue, forKey: Self.storageKey)
    }

    func setAlternateAppIcon(_ icon: AppIcon) {
#if targetEnvironment(simulator)
        errorMessage = "Alternate app icons are not supported on the iOS Simulator."
        return
#else
        let iconName: String? = (icon != .primary) ? icon.rawValue : nil
        guard UIApplication.shared.alternateIconName != iconName else { return }
        errorMessage = nil
        UIApplication.shared.setAlternateIconName(iconName) { error in
            if let error {
                DispatchQueue.main.async {
                    self.errorMessage = error.localizedDescription
                    self.refresh()
                }
            } else {
                DispatchQueue.main.async {
                    self.appIcon = icon
                    UserDefaults.standard.set(icon.rawValue, forKey: Self.storageKey)
                }
            }
        }
#endif
    }
}

enum AppIcon: String, CaseIterable, Identifiable {
    case primary = "Blue ClearDay Icon"
    case green = "Green ClearDay Icon"
    case orange = "Orange ClearDay Icon"
    case pink = "Pink ClearDay Icon"
    case purple = "Purple ClearDay Icon"
    case yellow = "Yellow ClearDay Icon"

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .primary: return .blue
        case .green: return .green
        case .orange: return .orange
        case .pink: return .pink
        case .purple: return .purple
        case .yellow: return .yellow
        }
    }

    var previewAssetName: String {
        switch self {
        case .primary: return "Blue ClearDay Icon Export"
        case .green: return "Green ClearDay Icon Export"
        case .orange: return "Orange ClearDay Icon Export"
        case .pink: return "Pink ClearDay Icon Export"
        case .purple: return "Purple ClearDay Icon Export"
        case .yellow: return "Yellow ClearDay Icon Export"
        }
    }
}

struct AppIconChooser: View {
    @ObservedObject var model: AppIconModel
    let isPremiumUnlocked: Bool
    let onLockedSelection: (AppIcon) -> Void
    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(AppIcon.allCases) { icon in
                    let isLocked = icon != .primary && !isPremiumUnlocked
                    Button {
                        if isLocked {
                            onLockedSelection(icon)
                        } else {
                            model.setAlternateAppIcon(icon)
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 8) {
                                Image(uiImage: UIImage(named: icon.previewAssetName) ?? UIImage())
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 28, height: 28)
                                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                                Text(icon.rawValue)
                                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                                    .foregroundStyle(.primary)
                                    .lineLimit(2)
                            }

                            HStack(spacing: 6) {
                                Image(systemName: model.appIcon == icon ? "checkmark.circle.fill" : (isLocked ? "lock.circle" : "circle"))
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(model.appIcon == icon ? .primary : .secondary)
                                Text(model.appIcon == icon ? "Selected" : (isLocked ? "Unlock to use" : "Tap to apply"))
                                    .font(.system(size: 12, weight: .medium, design: .rounded))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color.white.opacity(0.7))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(icon.color.opacity(model.appIcon == icon ? 0.9 : 0.3), lineWidth: model.appIcon == icon ? 2 : 1)
                        )
                        .overlay(alignment: .topTrailing) {
                            if isLocked {
                                Text("Unlock")
                                    .font(.system(size: 10, weight: .bold, design: .rounded))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 4)
                                    .background(
                                        Capsule(style: .continuous)
                                            .fill(Color.white.opacity(colorScheme == .dark ? 0.12 : 0.82))
                                    )
                                    .glassEffect(.regular, in: .capsule)
                                    .padding(8)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }

            if let error = model.errorMessage {
                Text(error)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            }
        }
    }
}

#Preview {
    SettingsView(
        calendarStore: CalendarEventStore(),
        remindersStore: RemindersStore(),
        taskStore: TaskStore(),
        localEventStore: LocalEventStore(),
        cloudSync: CloudSyncManager(),
        enabledCalendar: .constant(true),
        enabledTodos: .constant(true),
        themeSelection: .constant(ThemeSelection.system.rawValue),
        bottomBarStyle: .constant(BottomBarStyleSelection.default.rawValue),
        onClose: {},
        onShowOnboarding: {},
        onShowUpdateNotes: {},
        onResetAllData: {}
    )
    .environmentObject(PremiumManager())
    .padding()
    .background(Color.black.opacity(0.2))
}
