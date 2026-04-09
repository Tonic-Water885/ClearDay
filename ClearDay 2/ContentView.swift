//
//  ContentView.swift
//  ClearDay 2
//
//  Created by John Garrett on 05/02/2026.
//

import SwiftUI
import Combine
import UserNotifications

@MainActor
final class NotificationManager: ObservableObject {
    private let center = UNUserNotificationCenter.current()

    func requestAuthorization(completion: @escaping (Bool) -> Void) {
        center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            DispatchQueue.main.async {
                completion(granted)
            }
        }
    }

    func clearAll() {
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
    }

    func scheduleEventNotifications(events: [DayEvent], on date: Date) {
        let now = Date()
        let upcoming = events.filter { $0.startDate(on: date) > now }
        let formatter = DateFormatter()
        formatter.dateFormat = "h:mm a"
        for event in upcoming {
            let startDate = event.startDate(on: date)
            let id = "event-\(event.id.uuidString)-\(Int(startDate.timeIntervalSince1970))"
            let content = UNMutableNotificationContent()
            content.title = event.title
            let timeString = formatter.string(from: startDate)
            if let location = event.location, !location.isEmpty {
                content.body = "Starts at \(timeString) • \(location)"
            } else {
                content.body = "Starts at \(timeString)"
            }
            content.sound = .default

            let triggerDate = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: startDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: triggerDate, repeats: false)
            let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
            center.add(request)
        }
    }

    func scheduleTaskSuggestionNotifications(entries: [TaskStore.SuggestionEntry]) {
        let day = Calendar.current.startOfDay(for: Date())
        for entry in entries {
            let overdue: Bool
            if let dueDate = entry.task.dueDate {
                overdue = Calendar.current.startOfDay(for: dueDate) < day
            } else {
                overdue = false
            }
            let id = "task-\(entry.task.id.uuidString)"
            let content = UNMutableNotificationContent()
            if overdue {
                content.title = "Overdue task"
                content.body = "You have an overdue task: \(entry.task.title). Let’s finish it today."
            } else {
                content.title = "Task check‑in"
                content.body = "This task has been waiting a week: \(entry.task.title). Consider knocking it out now."
            }
            content.sound = .default

            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 60, repeats: false)
            let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
            center.add(request)
        }
    }

    func scheduleFocusTimerNotification(endDate: Date, title: String) {
        let id = "focus-timer-end"
        let content = UNMutableNotificationContent()
        content.title = "Nice work!"
        content.body = "You finished your focus session: \(title). Take a breather or set your next goal."
        content.sound = .default

        let triggerDate = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: endDate)
        let trigger = UNCalendarNotificationTrigger(dateMatching: triggerDate, repeats: false)
        let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
        center.add(request)
    }

    func scheduleTestNotification() {
        scheduleTestNotification(title: "ClearDay Test", body: "Notifications are working.", seconds: 3)
    }

    func scheduleTestNotification(title: String, body: String, seconds: TimeInterval) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, seconds), repeats: false)
        let request = UNNotificationRequest(
            identifier: "test-\(UUID().uuidString)",
            content: content,
            trigger: trigger
        )
        center.add(request)
    }

    func scheduleDailySummaryNotification(taskCount: Int, eventCount: Int, date: Date) {
        let content = UNMutableNotificationContent()
        content.title = "Today’s overview"
        let taskPart = taskCount == 1 ? "1 task" : "\(taskCount) tasks"
        let eventPart = eventCount == 1 ? "1 event" : "\(eventCount) events"
        content.body = "You have \(taskPart) and \(eventPart) today."
        content.sound = .default

        var components = Calendar.current.dateComponents([.year, .month, .day], from: date)
        components.hour = 8
        components.minute = 0

        var triggerDate = Calendar.current.date(from: components) ?? date
        if triggerDate < Date() {
            triggerDate = Calendar.current.date(byAdding: .day, value: 1, to: triggerDate) ?? triggerDate
        }

        let triggerComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: triggerDate)
        let trigger = UNCalendarNotificationTrigger(dateMatching: triggerComponents, repeats: false)
        let request = UNNotificationRequest(identifier: "daily-summary", content: content, trigger: trigger)
        center.add(request)
    }
}

struct ContentView: View {
    private let windowSize = 30

    @State private var baseDate = Calendar.current.startOfDay(for: Date())
    @State private var selectedDayIndex = 30
    @State private var preservedHour: Int = Calendar.current.component(.hour, from: Date())
    @State private var sharedScrollPosition = ScrollPosition()
    @State private var sharedScrollOffset: CGFloat? = nil
    @StateObject private var calendarStore = CalendarEventStore()
    @StateObject private var localEventStore = LocalEventStore()
    @StateObject private var remindersStore = RemindersStore()

    private let dataStore = DayScheduleStore.empty()

    private enum AppMode: String {
        case calendar
        case todos
        case focus

        mutating func advance() {
            switch self {
            case .calendar:
                self = .todos
            case .todos:
                self = .focus
            case .focus:
                self = .calendar
            }
        }
    }

    @AppStorage("appMode") private var storedAppMode: String = AppMode.calendar.rawValue
    @State private var appMode: AppMode = .calendar
    @AppStorage("enabledCalendar") private var enabledCalendar = true
    @AppStorage("enabledTodos") private var enabledTodos = true
    @AppStorage("themeSelection") private var storedThemeSelection = ThemeSelection.system.rawValue
    @AppStorage("bottomBarStyle") private var storedBottomBarStyle = BottomBarStyleSelection.default.rawValue
    @AppStorage("notificationsEnabled") private var notificationsEnabled = true
    @AppStorage("notificationFocusEnd") private var notificationFocusEnd = true
    @AppStorage("notificationDailySummary") private var notificationDailySummary = false
    @AppStorage("notificationEventAlerts") private var notificationEventAlerts = true
    @AppStorage("notificationTaskAlerts") private var notificationTaskAlerts = true
    @AppStorage("onboardingComplete") private var onboardingComplete = false
    @AppStorage("showOnboarding") private var showOnboarding = false
    @AppStorage("appleCalendarEnabled") private var appleCalendarEnabled = true
    @AppStorage("appleRemindersEnabled") private var appleRemindersEnabled = true
    @AppStorage("syncEnabled") private var syncEnabled = false
    @AppStorage("lastSeenUpdateVersion") private var lastSeenUpdateVersion = ""
    @AppStorage(PremiumManager.initialPaywallShownKey) private var hasShownInitialPaywall = false
    @StateObject private var taskStore = TaskStore()
    @StateObject private var cloudSyncManager = CloudSyncManager()
    @State private var showPriorityMenu = false
    @State private var focusedPriority: Task.Priority? = nil
    @State private var showingDuePicker = false
    @State private var showingAddEvent = false
    @State private var addEventPresetDraft: AddEventDraft? = nil
    @State private var showingSettings = false
    @State private var showingQuickMenu = false
    @State private var showingMonthPicker = false
    @State private var showingPremiumPaywall = false
    @State private var showingUpdateNotes = false
    @State private var selectedEvent: DayEvent? = nil
    @State private var editingEvent: DayEvent? = nil
    @State private var pendingEditScope: EventEditScope? = nil
    @State private var pendingDeleteScope: EventEditScope? = nil
    @State private var editScope: EventEditScope = .single
    @State private var focusSelection: FocusTimerView.Selection = .none
    @State private var focusStartTrigger = 0
    @State private var focusFinishTrigger = 0
    @State private var focusPresetMinutes = 30
    @State private var focusIsRunning = false
    @StateObject private var notificationManager = NotificationManager()
    @EnvironmentObject private var premiumManager: PremiumManager
    @EnvironmentObject private var watchSyncManager: WatchSyncManager
    @State private var now = Date()
    @State private var recenterTrigger = 0

    @AppStorage("focusIsRunning") private var storedFocusIsRunning = false
    @AppStorage("focusEndTimestamp") private var storedFocusEndTimestamp: Double = 0
    @AppStorage("focusRemainingSeconds") private var storedFocusRemainingSeconds: Int = 0
    @AppStorage("focusTotalSeconds") private var storedFocusTotalSeconds: Int = 0
    @AppStorage("focusDidComplete") private var focusDidComplete = false
    @Namespace private var menuNamespace
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme

    private let focusWidgetSyncKey = "WidgetSharedStore.focusSync.v1"
    private let currentUpdateVersion = "2.3"

    private var dates: [Date] {
        let calendar = Calendar.current
        return (-windowSize...windowSize).compactMap { calendar.date(byAdding: .day, value: $0, to: baseDate) }
    }

    private var selectedDate: Date {
        dates.indices.contains(selectedDayIndex) ? dates[selectedDayIndex] : baseDate
    }

    private var selectedMergedSchedule: DaySchedule {
        let baseSchedule = dataStore.schedule(for: selectedDate)
        let events = mergedEvents(for: selectedDate)
        return baseSchedule.merging(events)
    }

    private var baseLayer: some View {
        ZStack(alignment: .bottom) {
            if appMode == .calendar {
                calendarView
            } else if appMode == .todos {
                todoView
            } else {
                focusView
            }
        }
    }

    private var focusPillOverlay: some View {
        Group {
            if appMode != .focus, storedFocusIsRunning || focusDidComplete {
                FocusNowPill(
                    endTimestamp: storedFocusEndTimestamp,
                    remainingSeconds: storedFocusRemainingSeconds,
                    isComplete: focusDidComplete
                )
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .transition(.move(edge: .top).combined(with: .opacity))
                .animation(.spring(response: 0.35, dampingFraction: 0.85), value: storedFocusIsRunning)
            }
        }
    }

    private var priorityDimmerOverlay: some View {
        Group {
            if showPriorityMenu {
                Color.black.opacity(0.25)
                    .ignoresSafeArea()
                    .onTapGesture {
                        showPriorityMenu = false
                    }
            }
        }
    }

    private var quickMenuOverlay: some View {
        Group {
            if showingQuickMenu {
                ZStack {
                    Color.black.opacity(0.22)
                        .ignoresSafeArea()
                        .onTapGesture {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                                showingQuickMenu = false
                            }
                        }

                    QuickMenuView(
                        onSelectCalendar: {
                            appMode = .calendar
                            showingQuickMenu = false
                        },
                        onSelectTodos: {
                            appMode = .todos
                            showingQuickMenu = false
                        }
                    )
                    .padding(.horizontal, 24)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                .zIndex(6)
            }
        }
    }

    private var monthPickerOverlay: some View {
        Group {
            if showingMonthPicker {
                MonthPickerView(
                    selectedDate: selectedDate,
                    onSelect: { date in
                        applySelectedDate(date)
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.9)) {
                            showingMonthPicker = false
                        }
                    },
                    onDismiss: {
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.9)) {
                            showingMonthPicker = false
                        }
                    }
                )
                .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
                .zIndex(7)
            }
        }
    }

    private var eventDetailOverlay: some View {
        Group {
            if let event = selectedEvent, !showingAddEvent, editingEvent == nil {
                EventDetailCard(
                    event: event,
                    date: selectedDate,
                    canEdit: !isTaskCalendarEvent(event),
                    onClose: { selectedEvent = nil },
                    onEdit: {
                        if event.seriesID != nil {
                            pendingEditScope = .single
                        } else {
                            editScope = .single
                            selectedEvent = nil
                            editingEvent = event
                        }
                    },
                    onDelete: {
                        if event.seriesID != nil {
                            pendingDeleteScope = .single
                        } else {
                            deleteEvent(event)
                            selectedEvent = nil
                        }
                    }
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    private var addEventOverlay: some View {
        Group {
            if showingAddEvent {
                ZStack {
                    Rectangle()
                        .fill(Color.black.opacity(0.3))
                        .ignoresSafeArea(.all)
                        .ignoresSafeArea(.keyboard, edges: .bottom)
                        .onTapGesture {
                            showingAddEvent = false
                            addEventPresetDraft = nil
                        }

                    AddEventCard(
                        date: selectedDate,
                        calendarOptions: calendarStore.calendarOptions,
                        initialDraft: addEventPresetDraft,
                        showsBackdrop: false,
                        isPresented: $showingAddEvent,
                        onSave: { payload in
                            let calendar = Calendar.current
                            let seriesID = payload.seriesID ?? (payload.repeatRule != nil ? UUID() : nil)
                            let occurrences = repeatedDates(for: payload, calendar: calendar)
                            for date in occurrences {
                                let day = calendar.startOfDay(for: date)
                                let timeComponents = calendar.dateComponents([.hour, .minute], from: payload.time)
                                let startMinutes = (timeComponents.hour ?? 0) * 60 + (timeComponents.minute ?? 0)
                                let event = DayEvent(
                                    date: day,
                                    startMinutes: startMinutes,
                                    durationMinutes: max(payload.durationMinutes, 0),
                                    category: payload.calendarName,
                                    title: payload.title,
                                    detail: payload.notes.isEmpty ? nil : payload.notes,
                                    location: payload.location.isEmpty ? nil : payload.location,
                                    calendarName: payload.calendarName,
                                    repeatRule: payload.repeatRule,
                                    color: payload.calendarColor,
                                    seriesID: seriesID,
                                    isLocal: true
                                )
                                localEventStore.addEvent(event, on: day)
                                _Concurrency.Task {
                                    await calendarStore.syncLocalEventToAppleCalendar(event)
                                }
                            }
                            addEventPresetDraft = nil
                        },
                        onCreateCalendar: { name, color in
                            calendarStore.addCustomCalendar(name: name, color: color)
                        }
                    )
                    .padding(.bottom, 12)
                }
                .transition(.opacity.combined(with: .scale))
            }
        }
    }

    private var editEventOverlay: some View {
        Group {
            if let event = editingEvent {
                ZStack {
                    Rectangle()
                        .fill(Color.black.opacity(0.3))
                        .ignoresSafeArea(.all)
                        .ignoresSafeArea(.keyboard, edges: .bottom)
                        .onTapGesture { editingEvent = nil }

                    AddEventCard(
                        date: event.date,
                        calendarOptions: calendarStore.calendarOptions,
                        initialDraft: draft(from: event),
                        showsBackdrop: false,
                        isPresented: Binding(
                            get: { editingEvent != nil },
                            set: { newValue in
                                if !newValue {
                                    editingEvent = nil
                                }
                            }
                        ),
                        onSave: { payload in
                            let updated = buildUpdatedEvent(from: event, payload: payload)
                            if let seriesID = event.seriesID, editScope == .future {
                                localEventStore.updateSeries(seriesID, from: event.date, with: updated)
                                selectedEvent = updated
                                _Concurrency.Task {
                                    await calendarStore.syncLocalEventsToAppleCalendar(localEventStore.localEventsForSync())
                                }
                                refreshEventDays([event.date, updated.date])
                            } else if event.seriesID != nil && editScope == .single {
                                // Break this instance out of the series.
                                let standalone = DayEvent(
                                    id: updated.id,
                                    date: updated.date,
                                    startMinutes: updated.startMinutes,
                                    durationMinutes: updated.durationMinutes,
                                    category: updated.category,
                                    title: updated.title,
                                    detail: updated.detail,
                                    location: updated.location,
                                    calendarName: updated.calendarName,
                                    repeatRule: nil,
                                    color: updated.color,
                                    externalEventIdentifier: nil,
                                    seriesID: nil,
                                    isLocal: true
                                )
                                localEventStore.deleteEvent(event, on: event.date)
                                localEventStore.addEvent(standalone, on: standalone.date)
                                selectedEvent = standalone
                                _Concurrency.Task {
                                    calendarStore.deleteLocalEventFromAppleCalendar(event)
                                    await calendarStore.syncLocalEventToAppleCalendar(standalone)
                                }
                                refreshEventDays([event.date, standalone.date])
                            } else {
                                if event.isLocal {
                                    if updated.date != event.date {
                                        localEventStore.deleteEvent(event, on: event.date)
                                        localEventStore.addEvent(updated, on: updated.date)
                                        _Concurrency.Task {
                                            calendarStore.deleteLocalEventFromAppleCalendar(event)
                                            await calendarStore.syncLocalEventToAppleCalendar(updated)
                                        }
                                    } else {
                                        localEventStore.updateEvent(updated, on: event.date)
                                        _Concurrency.Task {
                                            await calendarStore.syncLocalEventToAppleCalendar(updated)
                                        }
                                    }
                                } else {
                                    calendarStore.updateAppleCalendarEvent(
                                        event,
                                        title: updated.title,
                                        startDate: updated.startDate(on: updated.date),
                                        endDate: updated.endDate(on: updated.date),
                                        location: updated.location ?? "",
                                        notes: updated.detail ?? "",
                                        calendarName: updated.calendarName ?? updated.category,
                                        isAllDay: updated.durationMinutes >= 24 * 60
                                    )
                                }
                                selectedEvent = updated
                                refreshEventDays([event.date, updated.date])
                            }
                            editingEvent = nil
                        },
                        onCreateCalendar: { name, color in
                            calendarStore.addCustomCalendar(name: name, color: color)
                        }
                    )
                    .padding(.bottom, 12)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    private func bottomBarOverlay(pillInfo: PillInfo) -> some View {
        GlassEffectContainer(spacing: 16) {
            if !showPriorityMenu && !showingDuePicker && !showingAddEvent && !showingSettings && !showingQuickMenu && !showingMonthPicker && selectedEvent == nil && editingEvent == nil {
                BottomControlBar(
                    style: bottomBarStyleSelection,
                    pillInfo: pillInfo,
                    leftSystemImage: leftButtonIcon,
                    onLeftTap: {
                        withAnimation(.easeOut(duration: 0.2)) {
                            handleLeftButtonTap()
                        }
                    },
                    onLeftLongPress: {},
                    leftEnabled: leftButtonEnabled,
                    rightSystemImage: rightButtonIcon,
                    onRightTap: {
                        if appMode == .todos {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                                showPriorityMenu.toggle()
                            }
                        } else if appMode == .calendar {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                                addEventPresetDraft = nil
                                showingAddEvent = true
                            }
                        } else if appMode == .focus {
                            focusFinishTrigger += 1
                        }
                    },
                    onPillTap: {
                        switch appMode {
                        case .focus:
                            focusStartTrigger += 1
                        case .calendar:
                            if Calendar.current.isDateInToday(selectedDate) {
                                recenterTimelineToCurrentTime()
                            } else {
                                recenterToToday()
                            }
                        case .todos:
                            break
                        }
                    },
                    rightPresets: nil,
                    onPresetSelect: { minutes in
                        focusPresetMinutes = minutes
                    },
                    rightGlassID: appMode == .todos ? "addMenu" : nil,
                    glassNamespace: menuNamespace
                )
            }

            if showPriorityMenu {
                PriorityMenuCard { priority in
                    focusedPriority = priority
                    showPriorityMenu = false
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
                .glassEffectID("addMenu", in: menuNamespace)
                .glassEffectTransition(.matchedGeometry)
            }
        }
        .zIndex(3)
    }

    private var calendarView: some View {
        let calendar = Calendar.current
        return TabView(selection: $selectedDayIndex) {
            ForEach(dates.indices, id: \.self) { index in
                let date = dates[index]
                let baseSchedule = dataStore.schedule(for: date)
                let mergedSchedule = baseSchedule.merging(
                    mergedEvents(for: date)
                )

                DayTimelineView(
                    date: date,
                    schedule: mergedSchedule,
                    preservedHour: $preservedHour,
                    isSelected: index == selectedDayIndex,
                    sharedScrollPosition: $sharedScrollPosition,
                    sharedScrollOffset: $sharedScrollOffset,
                    recenterTrigger: $recenterTrigger,
                    onAppearLoad: {
                        if index == selectedDayIndex {
                            calendarStore.loadEvents(for: date, force: true)
                        }
                    },
                    onEventTap: { event in
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                            selectedEvent = event
                        }
                    },
                    onRequestToday: {
                        recenterToToday()
                    },
                    onAddEvent: { presetDate in
                        addEventPresetDraft = presetDraft(for: presetDate)
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                            showingAddEvent = true
                        }
                    }
                )
                .tag(index)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .ignoresSafeArea()
        .safeAreaInset(edge: .top, spacing: 0) {
            calendarHeaderBar
        }
        .onChange(of: selectedDayIndex) { _, newValue in
            let lastIndex = dates.count - 1
            guard newValue == 0 || newValue == lastIndex else { return }

            if newValue == 0 {
                baseDate = calendar.date(byAdding: .day, value: -windowSize, to: baseDate) ?? baseDate
            } else {
                baseDate = calendar.date(byAdding: .day, value: windowSize, to: baseDate) ?? baseDate
            }

            DispatchQueue.main.async {
                selectedDayIndex = windowSize
            }
        }
        .onChange(of: selectedDayIndex) { _, newValue in
            guard dates.indices.contains(newValue) else { return }
            let selectedDate = dates[newValue]
            calendarStore.loadEvents(for: selectedDate, force: true)

            if newValue > 0 {
                calendarStore.loadEvents(for: dates[newValue - 1], force: false)
            }
            if newValue + 1 < dates.count {
                calendarStore.loadEvents(for: dates[newValue + 1], force: false)
            }
        }
    }

    private var todoView: some View {
        TodoHomeView(
            date: selectedDate,
            taskStore: taskStore,
            remindersStore: remindersStore,
            cloudSync: cloudSyncManager,
            focusedPriority: $focusedPriority,
            isShowingDuePicker: $showingDuePicker,
            onFocusTask: { task in
                focusSelection = .task(task)
                appMode = .focus
            },
            onOpenSettings: {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                    showingSettings = true
                }
            }
        )
        .ignoresSafeArea()
    }

    private var focusView: some View {
        FocusTimerView(
            date: selectedDate,
            selection: $focusSelection,
            startTrigger: $focusStartTrigger,
            finishTrigger: $focusFinishTrigger,
            presetMinutes: $focusPresetMinutes,
            isRunning: $focusIsRunning,
            onCompleteTask: { task in
                if task.reminderID != nil {
                    remindersStore.toggleCompletion(for: task)
                } else {
                    taskStore.toggle(task, on: selectedDate)
                }
            },
            onFinish: {
                exitFocusMode()
            }
        )
        .ignoresSafeArea()
    }

    var body: some View {
        mainContent
            .confirmationDialog("Edit repeating event", isPresented: Binding(get: { pendingEditScope != nil }, set: { if !$0 { pendingEditScope = nil } })) {
            Button("Edit This Event") {
                if let event = selectedEvent {
                    editScope = .single
                    selectedEvent = nil
                    editingEvent = event
                }
                pendingEditScope = nil
            }
            Button("Edit All Future") {
                if let event = selectedEvent {
                    editScope = .future
                    selectedEvent = nil
                    editingEvent = event
                }
                pendingEditScope = nil
            }
            Button("Cancel", role: .cancel) {
                pendingEditScope = nil
            }
        }
        .confirmationDialog("Delete repeating event", isPresented: Binding(get: { pendingDeleteScope != nil }, set: { if !$0 { pendingDeleteScope = nil } })) {
            Button("Delete This Event", role: .destructive) {
                if let event = selectedEvent {
                    deleteEvent(event)
                }
                selectedEvent = nil
                pendingDeleteScope = nil
            }
            Button("Delete All Future", role: .destructive) {
                if let event = selectedEvent, let seriesID = event.seriesID {
                    localEventStore.deleteSeries(seriesID, from: event.date)
                    _Concurrency.Task {
                        await calendarStore.syncLocalEventsToAppleCalendar(localEventStore.localEventsForSync())
                    }
                    refreshEventDays([event.date])
                }
                selectedEvent = nil
                pendingDeleteScope = nil
            }
            Button("Cancel", role: .cancel) {
                pendingDeleteScope = nil
            }
        }
    }

    private var mainContent: some View {
        let pillInfo = currentPillInfoForMode(selectedDate: selectedDate, schedule: selectedMergedSchedule, now: now)
        return configuredMainContent(layeredContent(pillInfo: pillInfo))
    }

    private func configuredMainContent<Content: View>(_ content: Content) -> some View {
        let withTask = AnyView(
            content.task {
                await handleInitialContentLoad()
            }
        )
        let withTimers = AnyView(
            withTask
                .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { value in
                    now = value
                }
                .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { _ in
                    cloudSyncManager.syncIfNeeded()
                }
        )
        let withLifecycle = AnyView(
            withTimers
                .onChange(of: scenePhase) { _, phase in
                    handleScenePhaseChange(phase)
                }
                .onAppear {
                    handleContentAppear()
                }
                .onChange(of: appMode) { _, newValue in
                    storedAppMode = newValue.rawValue
                    handleModeChange(newValue)
                }
        )
        let withSettingsAndNotifications = AnyView(
            withLifecycle
                .onChange(of: enabledCalendar) { _, _ in
                    enforceEnabledAppMode()
                }
                .onChange(of: enabledTodos) { _, _ in
                    enforceEnabledAppMode()
                }
                .onChange(of: notificationsEnabled) { _, _ in
                    scheduleNotifications()
                }
                .onChange(of: notificationFocusEnd) { _, _ in
                    scheduleNotifications()
                }
                .onChange(of: notificationEventAlerts) { _, _ in
                    scheduleNotifications()
                }
                .onChange(of: notificationTaskAlerts) { _, _ in
                    scheduleNotifications()
                }
            .onChange(of: appleRemindersEnabled) { _, newValue in
                remindersStore.setIntegrationEnabled(newValue)
                if !newValue {
                    taskStore.updateReminderTasks([:])
                }
            }
                .onChange(of: storedFocusEndTimestamp) { _, _ in
                    scheduleNotifications()
                }
                .onChange(of: focusIsRunning) { _, _ in
                    scheduleNotifications()
                }
                .onChange(of: onboardingComplete) { _, newValue in
                    if newValue {
                        scheduleNotifications()
                        if !premiumManager.isUnlocked && !hasShownInitialPaywall {
                            hasShownInitialPaywall = true
                            showingPremiumPaywall = true
                        }
                    }
                }
                .onChange(of: premiumManager.isUnlocked) { _, newValue in
                    if newValue {
                        showingPremiumPaywall = false
                    }
                    applyPremiumAccessState(isUnlocked: newValue)
                }
                .onChange(of: selectedDate) { _, _ in
                    scheduleNotifications()
                }
                .onChange(of: calendarStore.selectedCalendarIDs) { _, _ in
                    scheduleNotifications()
                }
        )
        let withSyncReceivers = AnyView(
            withSettingsAndNotifications
                .onReceive(calendarStore.objectWillChange) { _ in
                    updateSharedCalendarSnapshot()
                    watchSyncManager.sendSnapshotNow()
                }
                .onReceive(localEventStore.objectWillChange) { _ in
                    updateSharedCalendarSnapshot()
                    watchSyncManager.sendSnapshotNow()
                }
                .onReceive(taskStore.objectWillChange) { _ in
                    taskStore.refreshWidgetSnapshot(for: baseDate)
                    watchSyncManager.sendSnapshotNow()
                }
                .onReceive(remindersStore.$tasksByDay) { tasksByDay in
                    taskStore.updateReminderTasks(tasksByDay)
                    watchSyncManager.sendSnapshotNow()
                }
                .onReceive(taskStore.objectWillChange) { _ in
                    scheduleNotifications()
                }
                .onOpenURL { url in
                    handleDeepLink(url)
                }
        )
        return withSyncReceivers
            .fullScreenCover(
                isPresented: Binding(
                    get: { !onboardingComplete || showOnboarding },
                    set: { newValue in
                        if !newValue {
                            showOnboarding = false
                        }
                    }
                )
            ) {
                OnboardingView(
                    isPresented: Binding(
                        get: { !onboardingComplete || showOnboarding },
                        set: { newValue in
                            if !newValue {
                                showOnboarding = false
                            }
                        }
                    ),
                    calendarStore: calendarStore,
                    remindersStore: remindersStore
                )
            }
    }

    private var leftButtonIcon: String {
        if appMode == .focus {
            return "xmark"
        }
        let target = nextEnabledMode()
        return icon(for: target)
    }

    private var leftButtonEnabled: Bool {
        if appMode == .focus {
            return true
        }
        return enabledModes.count > 1 || !enabledModes.contains(appMode)
    }

    private var rightButtonIcon: String {
        switch appMode {
        case .calendar:
            return "plus"
        case .todos:
            return "plus"
        case .focus:
            return "checkmark"
        }
    }

    private func icon(for mode: AppMode) -> String {
        switch mode {
        case .calendar:
            return "calendar"
        case .todos:
            return "checkmark.circle"
        case .focus:
            return "timer"
        }
    }

    private func nextEnabledMode() -> AppMode {
        let modes = enabledModes
        if modes.count == 1 {
            return appMode
        }
        if let index = modes.firstIndex(of: appMode) {
            return modes[(index + 1) % modes.count]
        }
        return modes.first ?? appMode
    }

    private func handleLeftButtonTap() {
        if appMode == .focus {
            exitFocusMode()
        } else {
            advanceAppMode()
        }
    }

    private func currentPillInfoForMode(selectedDate: Date, schedule: DaySchedule, now: Date) -> PillInfo {
        if let status = cloudSyncManager.statusMessage {
            return PillInfo(title: "Sync", subtitle: status, compactText: "Sync")
        }
        switch appMode {
        case .calendar:
            return currentPillInfo(for: selectedDate, schedule: schedule, now: now)
        case .todos:
            let remainingLabel = remainingTaskCount == 1 ? "1 task remaining" : "\(remainingTaskCount) tasks remaining"
            return PillInfo(title: "To‑do list", subtitle: "\(remainingTaskCount) remaining", compactText: remainingLabel)
        case .focus:
            return focusPillInfo()
        }
    }

    private func focusPillInfo() -> PillInfo {
        let actionTitle = focusIsRunning ? "Pause timer" : "Start focus"
        switch focusSelection {
        case .none:
            return PillInfo(title: actionTitle, subtitle: "Select a task", compactText: actionTitle)
        case .task(let task):
            return PillInfo(title: actionTitle, subtitle: task.title, compactText: actionTitle)
        }
    }

    private func layeredContent(pillInfo: PillInfo) -> some View {
        baseLayer
            .overlay(alignment: .top) { focusPillOverlay }
            .overlay { priorityDimmerOverlay }
            .overlay { eventDetailOverlay }
            .overlay { quickMenuOverlay }
            .overlay { monthPickerOverlay }
            .overlay(alignment: .bottom) { bottomBarOverlay(pillInfo: pillInfo) }
            .animation(.spring(response: 0.35, dampingFraction: 0.85), value: selectedEvent?.id)
            .animation(.spring(response: 0.35, dampingFraction: 0.85), value: editingEvent?.id)
            .animation(.spring(response: 0.35, dampingFraction: 0.85), value: showingAddEvent)
            .animation(.spring(response: 0.4, dampingFraction: 0.9), value: showingMonthPicker)
            .preferredColorScheme(preferredColorScheme)
            .sheet(isPresented: $showingSettings) {
                SettingsView(
                    calendarStore: calendarStore,
                    remindersStore: remindersStore,
                    taskStore: taskStore,
                    localEventStore: localEventStore,
                    cloudSync: cloudSyncManager,
                    enabledCalendar: $enabledCalendar,
                    enabledTodos: $enabledTodos,
                    themeSelection: $storedThemeSelection,
                    bottomBarStyle: $storedBottomBarStyle,
                    onClose: {
                        showingSettings = false
                    },
                    onShowOnboarding: {
                        showingSettings = false
                        DispatchQueue.main.async {
                            showOnboarding = true
                        }
                    },
                    onShowUpdateNotes: {
                        showingSettings = false
                        DispatchQueue.main.async {
                            showingUpdateNotes = true
                        }
                    },
                    onResetAllData: {
                        _Concurrency.Task {
                            await resetAllAppData()
                        }
                    }
                )
                .environmentObject(premiumManager)
            }
            .sheet(isPresented: $showingPremiumPaywall) {
                PremiumPaywallView(source: .welcome)
                    .environmentObject(premiumManager)
            }
            .sheet(isPresented: $showingUpdateNotes, onDismiss: {
                lastSeenUpdateVersion = currentUpdateVersion
            }) {
                UpdateNotesSheet(
                    version: currentUpdateVersion,
                    onClose: {
                        showingUpdateNotes = false
                    }
                )
            }
            .sheet(item: $editingEvent) { event in
                AddEventSheet(
                    date: event.date,
                    mode: .edit,
                    calendarOptions: calendarStore.calendarOptions,
                    initialDraft: draft(from: event),
                    localEvents: localEventStore.localEventsForSync(),
                    isPresented: Binding(
                        get: { editingEvent != nil },
                        set: { newValue in
                            if !newValue {
                                editingEvent = nil
                            }
                        }
                    ),
                    loadAppleSuggestions: {
                        await calendarStore.historicalEvents(around: event.date)
                    },
                    onSave: { payload in
                        let updated = buildUpdatedEvent(from: event, payload: payload)
                        if let seriesID = event.seriesID, editScope == .future {
                            localEventStore.updateSeries(seriesID, from: event.date, with: updated)
                            selectedEvent = updated
                            _Concurrency.Task {
                                await calendarStore.syncLocalEventsToAppleCalendar(localEventStore.localEventsForSync())
                            }
                            refreshEventDays([event.date, updated.date])
                        } else if event.seriesID != nil && editScope == .single {
                            let standalone = DayEvent(
                                id: updated.id,
                                date: updated.date,
                                startMinutes: updated.startMinutes,
                                durationMinutes: updated.durationMinutes,
                                category: updated.category,
                                title: updated.title,
                                detail: updated.detail,
                                location: updated.location,
                                calendarName: updated.calendarName,
                                repeatRule: nil,
                                color: updated.color,
                                externalEventIdentifier: nil,
                                seriesID: nil,
                                isLocal: true
                            )
                            localEventStore.deleteEvent(event, on: event.date)
                            localEventStore.addEvent(standalone, on: standalone.date)
                            selectedEvent = standalone
                            _Concurrency.Task {
                                calendarStore.deleteLocalEventFromAppleCalendar(event)
                                await calendarStore.syncLocalEventToAppleCalendar(standalone)
                            }
                            refreshEventDays([event.date, standalone.date])
                        } else {
                            if event.isLocal {
                                if updated.date != event.date {
                                    localEventStore.deleteEvent(event, on: event.date)
                                    localEventStore.addEvent(updated, on: updated.date)
                                } else {
                                    localEventStore.updateEvent(updated, on: event.date)
                                }
                                _Concurrency.Task {
                                    calendarStore.deleteLocalEventFromAppleCalendar(event)
                                    await calendarStore.syncLocalEventToAppleCalendar(updated)
                                }
                            } else {
                                calendarStore.updateAppleCalendarEvent(
                                    event,
                                    title: updated.title,
                                    startDate: updated.startDate(on: updated.date),
                                    endDate: updated.endDate(on: updated.date),
                                    location: updated.location ?? "",
                                    notes: updated.detail ?? "",
                                    calendarName: updated.calendarName ?? updated.category,
                                    isAllDay: updated.durationMinutes >= 24 * 60
                                )
                            }
                            selectedEvent = updated
                            refreshEventDays([event.date, updated.date])
                        }
                        editingEvent = nil
                    },
                    onCreateCalendar: { name, color in
                        calendarStore.addCustomCalendar(name: name, color: color)
                    }
                )
            }
            .sheet(isPresented: $showingAddEvent, onDismiss: {
                addEventPresetDraft = nil
            }) {
                AddEventSheet(
                    date: selectedDate,
                    mode: .create,
                    calendarOptions: calendarStore.calendarOptions,
                    initialDraft: addEventPresetDraft,
                    localEvents: localEventStore.localEventsForSync(),
                    isPresented: $showingAddEvent,
                    loadAppleSuggestions: {
                        await calendarStore.historicalEvents(around: selectedDate)
                    },
                    onSave: { payload in
                        let calendar = Calendar.current
                        let seriesID = payload.seriesID ?? (payload.repeatRule != nil ? UUID() : nil)
                        let occurrences = repeatedDates(for: payload, calendar: calendar)
                        var savedDays: [Date] = []
                        for date in occurrences {
                            let day = calendar.startOfDay(for: date)
                            savedDays.append(day)
                            let timeComponents = calendar.dateComponents([.hour, .minute], from: payload.time)
                            let startMinutes = (timeComponents.hour ?? 0) * 60 + (timeComponents.minute ?? 0)
                            let event = DayEvent(
                                date: day,
                                startMinutes: startMinutes,
                                durationMinutes: max(payload.durationMinutes, 0),
                                category: payload.calendarName,
                                title: payload.title,
                                detail: payload.notes.isEmpty ? nil : payload.notes,
                                location: payload.location.isEmpty ? nil : payload.location,
                                calendarName: payload.calendarName,
                                repeatRule: payload.repeatRule,
                                color: payload.calendarColor,
                                seriesID: seriesID,
                                isLocal: true
                            )
                            localEventStore.addEvent(event, on: day)
                            _Concurrency.Task {
                                await calendarStore.syncLocalEventToAppleCalendar(event)
                            }
                        }
                        addEventPresetDraft = nil
                        refreshEventDays(savedDays)
                    },
                    onCreateCalendar: { name, color in
                        calendarStore.addCustomCalendar(name: name, color: color)
                    }
                )
            }
    }

    private func currentPillInfo(for date: Date, schedule: DaySchedule, now: Date) -> PillInfo {
        let calendar = Calendar.current
        if !calendar.isDateInToday(date) {
            let formatter = DateFormatter()
            formatter.dateFormat = "EEE, MMM d"
            let dateLabel = formatter.string(from: date)
            return PillInfo(title: dateLabel, subtitle: "Jump to current time", compactText: dateLabel)
        }

        let sortedEvents = schedule.events
            .filter { !isAllDayEvent($0) }
            .sorted { $0.startDate(on: date) < $1.startDate(on: date) }

        if let current = sortedEvents.first(where: { $0.isCurrent(on: date) }) {
            let end = current.endDate(on: date)
            let minutes = max(Int(end.timeIntervalSince(now) / 60), 1)
            let remaining = minutes == 1 ? "1 min left" : "\(minutes) mins left"
            return PillInfo(title: current.title, subtitle: remaining, compactText: "\(current.title) • \(remaining)")
        }

        if let next = sortedEvents.first(where: { $0.startDate(on: date) > now }) {
            let minutes = max(Int(next.startDate(on: date).timeIntervalSince(now) / 60), 1)
            if minutes <= 15 {
                let label = minutes == 1 ? "In 1 min" : "In \(minutes) mins"
                return PillInfo(title: label, subtitle: next.title, compactText: "Free time")
            }
            return PillInfo(title: "Free time", subtitle: "Next at \(next.startTimeLabel)", compactText: "Free time")
        }

        return PillInfo(title: "Free time", subtitle: "No more events", compactText: "Free time")
    }

    private var bottomBarStyleSelection: BottomBarStyleSelection {
        BottomBarStyleSelection(rawValue: storedBottomBarStyle) ?? .default
    }

    private var calendarHeaderBar: some View {
        HStack(spacing: 10) {
            Button {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.9)) {
                    showingMonthPicker = true
                }
            } label: {
                HStack {
                    Text(selectedDate.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .frame(height: 42)
                .frame(maxWidth: .infinity)
                .background(
                    Capsule()
                        .fill(Color.white.opacity(colorScheme == .dark ? 0.12 : 0.72))
                        .overlay(
                            Capsule()
                                .stroke(Color.white.opacity(colorScheme == .dark ? 0.18 : 0.5), lineWidth: 1)
                        )
                )
                .glassEffect(.regular, in: .capsule)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)

            Button {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                    showingSettings = true
                }
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 42, height: 42)
                    .background(
                        Circle()
                            .fill(Color.white.opacity(colorScheme == .dark ? 0.12 : 0.72))
                            .overlay(
                                Circle()
                                    .stroke(Color.white.opacity(colorScheme == .dark ? 0.18 : 0.5), lineWidth: 1)
                            )
                    )
                    .glassEffect(.regular, in: .circle)
                    .contentShape(Circle())
            }
            .buttonStyle(PressButtonStyle())
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 10)
    }

    private func shortDateString(from date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE, MMM d"
        return formatter.string(from: date)
    }

    private func isAllDayEvent(_ event: DayEvent) -> Bool {
        if event.durationMinutes >= 24 * 60 { return true }
        if event.startMinutes == 0 && event.durationMinutes >= 23 * 60 { return true }
        return false
    }

    private var remainingTaskCount: Int {
        taskStore.remainingCount(for: selectedDate)
    }

    private func handleModeChange(_ newMode: AppMode) {
        if newMode == .calendar {
            preservedHour = Calendar.current.component(.hour, from: Date())
            recenterToToday()
        } else if newMode == .todos {
            let today = Calendar.current.startOfDay(for: Date())
            taskStore.carryOverIfNeeded(to: today)
            applySelectedDate(today)
        }
    }

    private var preferredColorScheme: ColorScheme? {
        switch ThemeSelection(rawValue: storedThemeSelection) ?? .system {
        case .system:
            return nil
        case .light:
            return .light
        case .dark:
            return .dark
        }
    }

    private var enabledModes: [AppMode] {
        var modes: [AppMode] = []
        if enabledCalendar { modes.append(.calendar) }
        if enabledTodos { modes.append(.todos) }
        if storedFocusIsRunning || focusDidComplete || storedFocusRemainingSeconds < storedFocusTotalSeconds {
            modes.append(.focus)
        }
        return modes.isEmpty ? [.calendar] : modes
    }

    private func advanceAppMode() {
        let modes = enabledModes
        if let index = modes.firstIndex(of: appMode) {
            appMode = modes[(index + 1) % modes.count]
        } else {
            appMode = modes.first ?? .calendar
        }
    }

    private func enforceEnabledAppMode() {
        if appMode == .focus {
            return
        }
        let modes = enabledModes
        if !modes.contains(appMode) {
            appMode = modes.first ?? .calendar
        }
    }

    private func scheduleNotifications() {
        guard onboardingComplete else { return }
        if !notificationsEnabled {
            notificationManager.clearAll()
            return
        }

        notificationManager.requestAuthorization { granted in
            guard granted else { return }

            notificationManager.clearAll()

            let today = Calendar.current.startOfDay(for: Date())
            if notificationEventAlerts {
                let events = mergedEvents(for: today)
                notificationManager.scheduleEventNotifications(events: events, on: today)
            }

            if notificationTaskAlerts {
                let entries = taskStore.suggestionEntries(for: today)
                notificationManager.scheduleTaskSuggestionNotifications(entries: entries)
            }

            if notificationFocusEnd, focusIsRunning, storedFocusEndTimestamp > 0 {
                let endDate = Date(timeIntervalSince1970: storedFocusEndTimestamp)
                if endDate > Date() {
                    notificationManager.scheduleFocusTimerNotification(endDate: endDate, title: focusSelection.titleForNotification)
                }
            }

            if notificationDailySummary {
                let taskCount = taskStore.remainingCount(for: today)
                let eventCount = mergedEvents(for: today).count
                notificationManager.scheduleDailySummaryNotification(taskCount: taskCount, eventCount: eventCount, date: today)
            }
        }
    }

    private func handleScenePhaseChange(_ phase: ScenePhase) {
        if phase == .active {
            now = Date()
            let today = Calendar.current.startOfDay(for: now)
            taskStore.carryOverIfNeeded(to: today)
            applyWidgetFocusStateIfNeeded()
            taskStore.syncFromWidgetIfNeeded()
            taskStore.refreshWidgetSnapshot(for: today)
            cloudSyncManager.syncIfNeeded()
        }
    }

    private func handleContentAppear() {
        let currentIconRaw = UIApplication.shared.alternateIconName ?? AppIcon.primary.rawValue
        UserDefaults.standard.set(currentIconRaw, forKey: AppIconModel.storageKey)
        appMode = AppMode(rawValue: storedAppMode) ?? .calendar
        if !onboardingComplete {
            lastSeenUpdateVersion = currentUpdateVersion
        } else if lastSeenUpdateVersion != currentUpdateVersion {
            showingUpdateNotes = true
        }
        if !enabledCalendar && !enabledTodos {
            enabledCalendar = true
        }
        let today = Calendar.current.startOfDay(for: Date())
        taskStore.carryOverIfNeeded(to: today)
        applyPremiumAccessState(isUnlocked: premiumManager.isUnlocked)
        enforceEnabledAppMode()
        applyWidgetFocusStateIfNeeded()
        taskStore.syncFromWidgetIfNeeded()
        calendarStore.setIntegrationEnabled(appleCalendarEnabled)
        remindersStore.setIntegrationEnabled(appleRemindersEnabled)
        cloudSyncManager.configure(taskStore: taskStore, localEventStore: localEventStore)
        watchSyncManager.configure(taskStore: taskStore, calendarStore: calendarStore, localEventStore: localEventStore)
        watchSyncManager.sendSnapshotNow()
        cloudSyncManager.syncIfNeeded()
        scheduleNotifications()
        updateSharedCalendarSnapshot()
        taskStore.refreshWidgetSnapshot(for: today)
    }

    private func handleInitialContentLoad() async {
        guard onboardingComplete else { return }
        let today = Calendar.current.startOfDay(for: Date())
        taskStore.carryOverIfNeeded(to: today)
        calendarStore.setIntegrationEnabled(appleCalendarEnabled)
        await calendarStore.requestAccessIfNeeded()
        await remindersStore.requestAccessIfNeeded()
        if appleCalendarEnabled {
            calendarStore.loadEvents(for: baseDate, force: true)
        }
        if appleCalendarEnabled, let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: baseDate) {
            calendarStore.loadEvents(for: tomorrow, force: true)
        }
        updateSharedCalendarSnapshot()
        taskStore.refreshWidgetSnapshot(for: today)
        watchSyncManager.sendSnapshotNow()
    }

    private func applyPremiumAccessState(isUnlocked: Bool) {
        if !isUnlocked {
            syncEnabled = false
            if UIApplication.shared.alternateIconName != nil {
                UIApplication.shared.setAlternateIconName(nil) { _ in
                    UserDefaults.standard.set(AppIcon.primary.rawValue, forKey: AppIconModel.storageKey)
                }
            }
        }
        watchSyncManager.sendSnapshotNow()
    }

    private func applyWidgetFocusStateIfNeeded() {
        guard let updatedAt = WidgetSharedStore.focusStateUpdatedAt() else { return }
        let lastSync = UserDefaults.standard.double(forKey: focusWidgetSyncKey)
        guard updatedAt.timeIntervalSince1970 > lastSync else { return }
        guard let state = WidgetSharedStore.readFocusState() else { return }

        UserDefaults.standard.set(state.isRunning, forKey: "focusIsRunning")
        UserDefaults.standard.set(state.endTimestamp, forKey: "focusEndTimestamp")
        UserDefaults.standard.set(state.remainingSeconds, forKey: "focusRemainingSeconds")
        UserDefaults.standard.set(state.totalSeconds, forKey: "focusTotalSeconds")
        UserDefaults.standard.set(false, forKey: "focusDidComplete")
        UserDefaults.standard.set(updatedAt.timeIntervalSince1970, forKey: focusWidgetSyncKey)
    }

    private func mergedEvents(for date: Date) -> [DayEvent] {
        let localEvents = localEventStore.events(for: date)
        let localKeys = Set(localEventStore.storedEvents(for: date).map(eventDedupKey))
        let appleEvents = calendarStore.events(for: date)
            .filter { !localKeys.contains(eventDedupKey($0)) }
        let taskEvents = calendarTaskEvents(for: date)
        return (appleEvents + localEvents + taskEvents).sorted { lhs, rhs in
            if lhs.startMinutes != rhs.startMinutes {
                return lhs.startMinutes < rhs.startMinutes
            }
            if lhs.durationMinutes != rhs.durationMinutes {
                return lhs.durationMinutes > rhs.durationMinutes
            }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
    }

    private func calendarTaskEvents(for date: Date) -> [DayEvent] {
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: date)

        return taskStore.dueTasks(for: day).compactMap { task in
            guard let dueDate = task.dueDate else { return nil }
            if task.dueTimeEnabled {
                let components = calendar.dateComponents([.hour, .minute], from: dueDate)
                let startMinutes = (components.hour ?? 0) * 60 + (components.minute ?? 0)
                return DayEvent(
                    id: task.id,
                    date: day,
                    startMinutes: startMinutes,
                    durationMinutes: 0,
                    category: "Task",
                    title: task.title,
                    detail: nil,
                    location: nil,
                    calendarName: "Tasks",
                    repeatRule: task.repeatRule?.title,
                    color: task.priority.themeColor,
                    isLocal: false,
                    updatedAt: task.updatedAt,
                    isDeleted: false
                )
            }

            return DayEvent(
                id: task.id,
                date: day,
                startMinutes: 0,
                durationMinutes: 24 * 60,
                category: "Task",
                title: task.title,
                detail: nil,
                location: nil,
                calendarName: "Tasks",
                repeatRule: task.repeatRule?.title,
                color: task.priority.themeColor,
                isLocal: false,
                updatedAt: task.updatedAt,
                isDeleted: false
            )
        }
    }

    private func eventDedupKey(_ event: DayEvent) -> String {
        let title = event.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let location = (event.location ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let calendarName = (event.calendarName ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return "\(event.date.timeIntervalSince1970)|\(event.startMinutes)|\(event.durationMinutes)|\(title)|\(location)|\(calendarName)"
    }

    private func isTaskCalendarEvent(_ event: DayEvent) -> Bool {
        event.category == "Task" && event.calendarName == "Tasks" && event.externalEventIdentifier == nil && !event.isLocal
    }

    private func updateSharedCalendarSnapshot() {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let days = (0...2).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
        let widgetEvents = days.flatMap { day in
            let combined = mergedEvents(for: day)
            return combined.map { event in
                WidgetEvent(
                    id: event.id,
                    title: event.title,
                    startDate: event.startDate(on: day),
                    endDate: event.endDate(on: day),
                    colorComponents: WidgetSharedStore.rgbaComponents(from: event.color),
                    location: event.location,
                    calendarName: event.calendarName
                )
            }
        }
        let snapshot = WidgetCalendarSnapshot(date: today, events: widgetEvents)
        WidgetSharedStore.writeCalendarSnapshot(snapshot)
    }

    private func resetAllAppData() async {
        notificationManager.clearAll()
        showingSettings = false
        showingQuickMenu = false
        showingMonthPicker = false
        showingAddEvent = false
        selectedEvent = nil
        editingEvent = nil
        pendingEditScope = nil
        pendingDeleteScope = nil
        addEventPresetDraft = nil
        focusSelection = .none
        focusIsRunning = false
        focusStartTrigger = 0
        focusFinishTrigger = 0
        now = Date()

        await cloudSyncManager.resetAllData()
        await calendarStore.resetAllData()
        localEventStore.resetAllData()
        taskStore.resetAllData()
        remindersStore.resetAppState()

        if UIApplication.shared.alternateIconName != nil {
            try? await UIApplication.shared.setAlternateIconName(nil)
        }

        resetApplicationDefaults(preservingPremiumUnlock: premiumManager.isUnlocked)
        applyDefaultRuntimeStateAfterReset()
    }

    private func resetApplicationDefaults(preservingPremiumUnlock isPremiumUnlocked: Bool) {
        let defaults = UserDefaults.standard
        let preservedUnlock = defaults.bool(forKey: PremiumManager.entitlementDefaultsKey)
        if let bundleIdentifier = Bundle.main.bundleIdentifier {
            defaults.removePersistentDomain(forName: bundleIdentifier)
        }
        defaults.set(preservedUnlock || isPremiumUnlocked, forKey: PremiumManager.entitlementDefaultsKey)

        if let sharedDefaults = UserDefaults(suiteName: WidgetSharedStore.appGroupID) {
            sharedDefaults.removePersistentDomain(forName: WidgetSharedStore.appGroupID)
        }
    }

    private func applyDefaultRuntimeStateAfterReset() {
        let today = Calendar.current.startOfDay(for: Date())

        storedAppMode = AppMode.calendar.rawValue
        appMode = .calendar
        enabledCalendar = true
        enabledTodos = true
        storedThemeSelection = ThemeSelection.system.rawValue
        storedBottomBarStyle = BottomBarStyleSelection.default.rawValue
        notificationsEnabled = true
        notificationFocusEnd = true
        notificationDailySummary = false
        notificationEventAlerts = true
        notificationTaskAlerts = true
        onboardingComplete = false
        showOnboarding = true
        appleRemindersEnabled = true
        syncEnabled = false
        hasShownInitialPaywall = false
        storedFocusIsRunning = false
        storedFocusEndTimestamp = 0
        storedFocusRemainingSeconds = 0
        storedFocusTotalSeconds = 0
        focusDidComplete = false
        baseDate = today
        selectedDayIndex = windowSize
        preservedHour = Calendar.current.component(.hour, from: Date())
        recenterTrigger += 1

        WidgetSharedStore.writeFocusState(
            isRunning: false,
            endTimestamp: 0,
            remainingSeconds: 0,
            totalSeconds: 0,
            title: nil
        )
        WidgetSharedStore.writeTaskSnapshot(WidgetTaskSnapshot(date: today, tasks: []))
        WidgetSharedStore.writeCalendarSnapshot(WidgetCalendarSnapshot(date: today, events: []))
        watchSyncManager.sendSnapshotNow()
    }

    private func handleDeepLink(_ url: URL) {
        guard let scheme = url.scheme, scheme.lowercased() == "clearday2" else { return }
        let path = url.host ?? url.path
        if path.contains("add-event") {
            appMode = .calendar
            addEventPresetDraft = nil
            showingAddEvent = true
            return
        }
        if path.contains("calendar") {
            appMode = .calendar
            return
        }
        if path.contains("todos") {
            appMode = .todos
            return
        }
    }

    private func recenterToToday() {
        let today = Calendar.current.startOfDay(for: Date())
        baseDate = today
        selectedDayIndex = windowSize
        sharedScrollOffset = nil
        sharedScrollPosition = ScrollPosition()
        recenterTrigger += 1
    }

    private func recenterTimelineToCurrentTime() {
        sharedScrollOffset = nil
        recenterTrigger += 1
    }

    private func applySelectedDate(_ date: Date) {
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: date)
        let currentBase = calendar.startOfDay(for: baseDate)
        let delta = calendar.dateComponents([.day], from: currentBase, to: day).day ?? 0

        if abs(delta) <= windowSize {
            selectedDayIndex = windowSize + delta
        } else {
            baseDate = day
            selectedDayIndex = windowSize
            sharedScrollOffset = nil
            sharedScrollPosition = ScrollPosition()
            recenterTrigger += 1
        }
    }

    private func exitFocusMode() {
        if enabledTodos {
            appMode = .todos
        } else {
            appMode = .calendar
        }
    }

    private func draft(from event: DayEvent) -> AddEventDraft {
        let start = event.startDate(on: event.date)
        let end = event.endDate(on: event.date)
        return AddEventDraft(
            title: event.title,
            location: event.location ?? "",
            notes: event.detail ?? "",
            start: start,
            end: end,
            isAllDay: event.durationMinutes >= 24 * 60,
            calendarName: event.calendarName ?? event.category,
            repeatRule: event.repeatRule,
            seriesID: event.seriesID
        )
    }

    private func presetDraft(for date: Date) -> AddEventDraft {
        let calendar = Calendar.current
        let end = calendar.date(byAdding: .hour, value: 1, to: date) ?? date
        return AddEventDraft(
            title: "",
            location: "",
            notes: "",
            start: date,
            end: end,
            isAllDay: false,
            calendarName: "Personal",
            repeatRule: nil,
            seriesID: nil
        )
    }

    private func buildUpdatedEvent(from event: DayEvent, payload: AddEventPayload) -> DayEvent {
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: payload.date)
        let timeComponents = calendar.dateComponents([.hour, .minute], from: payload.time)
        let startMinutes = (timeComponents.hour ?? 0) * 60 + (timeComponents.minute ?? 0)
        return DayEvent(
            id: event.id,
            date: day,
            startMinutes: startMinutes,
            durationMinutes: max(payload.durationMinutes, 0),
            category: payload.calendarName,
            title: payload.title,
            detail: payload.notes.isEmpty ? nil : payload.notes,
            location: payload.location.isEmpty ? nil : payload.location,
            calendarName: payload.calendarName,
            repeatRule: payload.repeatRule,
            color: payload.calendarColor,
            externalEventIdentifier: event.externalEventIdentifier,
            seriesID: payload.seriesID ?? event.seriesID,
            isLocal: event.isLocal
        )
    }

    private func refreshEventDays(_ dates: [Date]) {
        let days = Set(dates.map { Calendar.current.startOfDay(for: $0) })
        for day in days {
            calendarStore.loadEvents(for: day, force: true)
        }
        updateSharedCalendarSnapshot()
        watchSyncManager.sendSnapshotNow()
    }

    private func deleteEvent(_ event: DayEvent) {
        if event.isLocal {
            localEventStore.deleteEvent(event, on: event.date)
            _Concurrency.Task {
                calendarStore.deleteLocalEventFromAppleCalendar(event)
            }
        } else {
            calendarStore.deleteAppleCalendarEvent(event)
        }
        refreshEventDays([event.date])
    }

    private func repeatedDates(for payload: AddEventPayload, calendar: Calendar) -> [Date] {
        let base = payload.date
        guard let rule = payload.repeatRule else { return [base] }
        let maxOccurrences = 30
        var dates: [Date] = [base]
        for index in 1..<maxOccurrences {
            let next: Date?
            switch rule {
            case "Daily":
                next = calendar.date(byAdding: .day, value: index, to: base)
            case "Weekly":
                next = calendar.date(byAdding: .weekOfYear, value: index, to: base)
            case "Monthly":
                next = calendar.date(byAdding: .month, value: index, to: base)
            default:
                next = nil
            }
            if let date = next {
                dates.append(date)
            }
        }
        return dates
    }

}

private struct FocusNowPill: View {
    let endTimestamp: Double
    let remainingSeconds: Int
    let isComplete: Bool

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            Text(label(at: context.date))
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(colorScheme == .dark ? Color.white : Color.black)
                .padding(.vertical, 8)
                .padding(.horizontal, 14)
                .background(
                    Capsule()
                        .fill(.ultraThinMaterial)
                        .overlay(
                            Capsule()
                                .stroke(Color.white.opacity(0.35), lineWidth: 1)
                        )
                )
                .glassEffect(.regular, in: .capsule)
        }
    }

    private func label(at now: Date) -> String {
        if isComplete {
            return "Done!"
        }
        let remaining: Int
        if endTimestamp > 0 {
            remaining = max(Int(Date(timeIntervalSince1970: endTimestamp).timeIntervalSince(now)), 0)
        } else {
            remaining = max(remainingSeconds, 0)
        }
        let minutes = remaining / 60
        let seconds = remaining % 60
        return String(format: "Focus %02d:%02d left", minutes, seconds)
    }
}

private struct AddEventPayload {
    let title: String
    let date: Date
    let time: Date
    let durationMinutes: Int
    let location: String
    let calendarName: String
    let repeatRule: String?
    let notes: String
    let calendarColor: Color
    let seriesID: UUID?
}

private struct UpdateNotesSheet: View {
    let version: String
    let onClose: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
                        Text("What’s new in \(version)")
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                            .foregroundStyle(.primary)

                        Text("Everything updated in this version.")
                            .font(.system(size: 16, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)

                        VStack(spacing: 12) {
                            updateRow(
                                title: "Tasks can show in Calendar",
                                body: "Due tasks can now appear directly in your calendar view, so it’s easier to see your whole day in one place.",
                                color: .blue,
                                systemImage: "calendar.badge.clock"
                            )
                            updateRow(
                                title: "Daily notes on the To-do page",
                                body: "You can keep a quick note for each day under your task lists.",
                                color: .teal,
                                systemImage: "note.text"
                            )
                            updateRow(
                                title: "Cleaner timeline options",
                                body: "The calendar timeline is smoother, with better empty-state handling and a tidier look.",
                                color: .orange,
                                systemImage: "sparkles"
                            )
                            updateRow(
                                title: "Bug fixes and performance improvements",
                                body: "A range of smaller fixes and stability updates are included in this release.",
                                color: .green,
                                systemImage: "wrench.and.screwdriver"
                            )
                        }
                    }
                    .padding(24)
                }

                Spacer(minLength: 0)

                Button(action: onClose) {
                    Text("Continue")
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                .fill(Color.blue.opacity(0.92))
                        )
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 24)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            .background(
                LinearGradient(
                    colors: colorScheme == .dark
                        ? [Color.black, Color(red: 0.10, green: 0.12, blue: 0.18)]
                        : [Color(red: 0.95, green: 0.97, blue: 1.0), Color(red: 0.90, green: 0.94, blue: 1.0)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .ignoresSafeArea()
            )
        }
        .presentationDetents([.medium, .large])
        .presentationContentInteraction(.scrolls)
        .presentationDragIndicator(.visible)
    }

    private func updateRow(title: String, body: String, color: Color, systemImage: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(color.opacity(colorScheme == .dark ? 0.26 : 0.14))
                    .frame(width: 42, height: 42)

                Image(systemName: systemImage)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(color)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .foregroundStyle(.primary)

                Text(body)
                    .font(.system(size: 14, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color.white.opacity(colorScheme == .dark ? 0.08 : 0.68))
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(Color.white.opacity(colorScheme == .dark ? 0.14 : 0.42), lineWidth: 1)
                )
        )
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
    }
}

private struct AddEventDraft {
    let title: String
    let location: String
    let notes: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    let calendarName: String
    let repeatRule: String?
    let seriesID: UUID?
}

private enum EventSuggestionSource {
    case local
    case appleCalendar
}

private struct EventSuggestion: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let draft: AddEventDraft
    let source: EventSuggestionSource
    let score: Int
}

private struct AddEventSheet: View {
    private enum Step {
        case title
        case details
    }

    enum Mode {
        case create
        case edit
    }

    let mode: Mode
    let date: Date
    let calendarOptions: [CalendarOption]
    let initialDraft: AddEventDraft?
    let localEvents: [DayEvent]
    @Binding var isPresented: Bool
    let loadAppleSuggestions: () async -> [DayEvent]
    let onSave: (AddEventPayload) -> Void
    let onCreateCalendar: (String, Color) -> String

    @State private var step: Step = .title
    @State private var title = ""
    @State private var location = ""
    @State private var eventDate: Date
    @State private var eventTime: Date
    @State private var endDate: Date
    @State private var endTime: Date
    @State private var calendarName = "Personal"
    @State private var repeatRule = "Never"
    @State private var notes = ""
    @State private var isAllDay = false
    @State private var isUpdatingEnd = false
    @State private var isUpdatingDuration = false
    @State private var durationOffsetMinutes = 60
    @State private var showingNewCalendar = false
    @State private var showingCalendarPicker = false
    @State private var newCalendarName = ""
    @State private var newCalendarColorIndex = 0
    @State private var appleHistory: [DayEvent] = []
    @State private var loadedAppleSuggestions = false

    @AppStorage("lastCalendarName") private var lastCalendarName: String = ""

    @FocusState private var titleFocused: Bool
    @Environment(\.colorScheme) private var colorScheme

    init(
        date: Date,
        mode: Mode = .create,
        calendarOptions: [CalendarOption],
        initialDraft: AddEventDraft? = nil,
        localEvents: [DayEvent],
        isPresented: Binding<Bool>,
        loadAppleSuggestions: @escaping () async -> [DayEvent],
        onSave: @escaping (AddEventPayload) -> Void,
        onCreateCalendar: @escaping (String, Color) -> String
    ) {
        self.date = date
        self.mode = mode
        self.calendarOptions = calendarOptions
        self.initialDraft = initialDraft
        self.localEvents = localEvents
        self._isPresented = isPresented
        self.loadAppleSuggestions = loadAppleSuggestions
        self.onSave = onSave
        self.onCreateCalendar = onCreateCalendar

        let now = Date()
        let calendar = Calendar.current
        let nextHour = calendar.nextDate(after: now, matching: DateComponents(minute: 0, second: 0), matchingPolicy: .nextTime) ?? now
        let baseDay = calendar.startOfDay(for: date)
        let timeComponents = calendar.dateComponents([.hour, .minute], from: nextHour)
        let start = calendar.date(bySettingHour: timeComponents.hour ?? 9, minute: timeComponents.minute ?? 0, second: 0, of: baseDay) ?? baseDay
        let end = calendar.date(byAdding: .hour, value: 1, to: start) ?? start

        _eventDate = State(initialValue: initialDraft?.start ?? start)
        _eventTime = State(initialValue: initialDraft?.start ?? start)
        _endDate = State(initialValue: initialDraft?.end ?? end)
        _endTime = State(initialValue: initialDraft?.end ?? end)
        _title = State(initialValue: initialDraft?.title ?? "")
        _location = State(initialValue: initialDraft?.location ?? "")
        _notes = State(initialValue: initialDraft?.notes ?? "")
        _isAllDay = State(initialValue: initialDraft?.isAllDay ?? false)
        _calendarName = State(initialValue: initialDraft?.calendarName ?? "Personal")
        _repeatRule = State(initialValue: initialDraft?.repeatRule ?? "Never")
        _durationOffsetMinutes = State(
            initialValue: max(Int((initialDraft?.end.timeIntervalSince(initialDraft?.start ?? start) ?? 3600) / 60), 0)
        )
        _step = State(initialValue: mode == .edit ? .details : .title)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 20) {
                        titleField

                        if step == .title {
                            suggestionsSection
                        } else {
                            detailsSection
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }

                footerButton
            }
            .background(sheetBackground.ignoresSafeArea())
            .task {
                guard !loadedAppleSuggestions else { return }
                loadedAppleSuggestions = true
                appleHistory = await loadAppleSuggestions()
            }
            .onAppear {
                if calendarList.contains(lastCalendarName) {
                    calendarName = lastCalendarName
                } else if let preferred = calendarList.first(where: { $0.lowercased() == "calendar" }) {
                    calendarName = preferred
                } else if let first = calendarList.first {
                    calendarName = first
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    titleFocused = step == .title
                }
            }
            .sheet(isPresented: $showingNewCalendar) {
                NewCalendarSheet(
                    name: $newCalendarName,
                    selectedIndex: $newCalendarColorIndex,
                    colors: presetCalendarColors
                ) { name, color in
                    calendarName = onCreateCalendar(name, color)
                    newCalendarName = ""
                    newCalendarColorIndex = 0
                    showingNewCalendar = false
                }
            }
            .sheet(isPresented: $showingCalendarPicker) {
                CalendarSelectionSheet(
                    options: calendarOptionsList,
                    selectedCalendarName: $calendarName
                )
            }
            .onChange(of: eventDate) { _, _ in
                updateEndFromStart()
            }
            .onChange(of: eventTime) { _, _ in
                updateEndFromStart()
            }
            .onChange(of: endDate) { _, _ in
                updateDurationFromEnd()
            }
            .onChange(of: endTime) { _, _ in
                updateDurationFromEnd()
            }
            .onChange(of: isAllDay) { _, newValue in
                if newValue {
                    endDate = eventDate
                } else {
                    updateEndFromStart()
                }
            }
            .onChange(of: title) { _, newValue in
                let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty {
                    if step == .details {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.9)) {
                            step = .title
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                            titleFocused = true
                        }
                    }
                    return
                }
                guard step == .title else { return }
                if visibleSuggestions.isEmpty {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.9)) {
                        step = .details
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                        titleFocused = true
                    }
                }
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            if step == .details {
                Button {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
                        step = .title
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        titleFocused = true
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(Color.white.opacity(colorScheme == .dark ? 0.10 : 0.72)))
                }
                .buttonStyle(.plain)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(headerTitle)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                Text(headerSubtitle)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                isPresented = false
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Color.white.opacity(colorScheme == .dark ? 0.10 : 0.72)))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 18)
    }

    private var titleField: some View {
        TextField("What’s the event?", text: $title)
            .font(.system(size: 24, weight: .semibold, design: .rounded))
            .padding(.horizontal, 20)
            .padding(.vertical, 18)
            .focused($titleFocused)
            .submitLabel(.next)
            .onSubmit {
                advanceFromTitle()
            }
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color.white.opacity(colorScheme == .dark ? 0.10 : 0.78))
                    .overlay(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .stroke(Color.white.opacity(colorScheme == .dark ? 0.16 : 0.56), lineWidth: 1)
                    )
            )
    }

    private var suggestionsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Suggestions")
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)

            if visibleSuggestions.isEmpty {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(Color.white.opacity(colorScheme == .dark ? 0.07 : 0.6))
                    .overlay(alignment: .leading) {
                        Text("Keep typing or press Next to add the details manually.")
                            .font(.system(size: 15, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 18)
                    }
                    .frame(height: 74)
            } else {
                VStack(spacing: 10) {
                    ForEach(visibleSuggestions) { suggestion in
                        Button {
                            applySuggestion(suggestion)
                        } label: {
                            HStack(alignment: .center, spacing: 14) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(suggestion.title)
                                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                                        .foregroundStyle(.primary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    Text(suggestion.subtitle)
                                        .font(.system(size: 13, weight: .medium, design: .rounded))
                                        .foregroundStyle(.secondary)
                                }

                                Text(suggestion.draft.calendarName)
                                    .font(.system(size: 11, weight: .bold, design: .rounded))
                                    .foregroundStyle(calendarColor(for: suggestion.draft.calendarName))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(
                                        Capsule()
                                            .fill(calendarColor(for: suggestion.draft.calendarName).opacity(0.14))
                                    )
                            }
                            .padding(.horizontal, 18)
                            .padding(.vertical, 16)
                            .background(
                                RoundedRectangle(cornerRadius: 22, style: .continuous)
                                    .fill(Color.white.opacity(colorScheme == .dark ? 0.08 : 0.68))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                                            .stroke(Color.white.opacity(colorScheme == .dark ? 0.12 : 0.48), lineWidth: 1)
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var detailsSection: some View {
        VStack(spacing: 16) {
            detailsCard
            notesCard
        }
    }

    private var detailsCard: some View {
        VStack(spacing: 0) {
            row(label: "All-day") {
                Toggle("", isOn: $isAllDay)
                    .labelsHidden()
                    .toggleStyle(SwitchToggleStyle(tint: .blue))
            }
            Divider()
            row(label: "Starts") {
                datePickerPill(selection: $eventDate, components: .date)
                if !isAllDay {
                    timePickerPill(selection: $eventTime)
                }
            }
            Divider()
            row(label: "Ends") {
                datePickerPill(selection: $endDate, components: .date)
                if !isAllDay {
                    timePickerPill(selection: $endTime)
                }
            }
            Divider()
            row(label: "Repeat") {
                menuPill(title: repeatRule) {
                    Picker("Repeat", selection: $repeatRule) {
                        ForEach(["Never", "Daily", "Weekly", "Monthly"], id: \.self) { rule in
                            Text(rule).tag(rule)
                        }
                    }
                }
            }
            Divider()
            row(label: "Calendar") {
                Button {
                    showingCalendarPicker = true
                } label: {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(calendarColor(for: calendarName))
                            .frame(width: 10, height: 10)
                        Text(calendarName)
                    }
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        Capsule().fill(Color.white.opacity(colorScheme == .dark ? 0.12 : 0.82))
                    )
                }
                .buttonStyle(.plain)
                Button(action: { showingNewCalendar = true }) {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            Divider()
            row(label: "Location") {
                TextField("Optional", text: $location)
                    .multilineTextAlignment(.trailing)
                    .font(.system(size: 15, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            }
        }
        .background(cardBackground)
    }

    private var notesCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Notes")
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)

            TextField("Optional notes", text: $notes, axis: .vertical)
                .lineLimit(4, reservesSpace: true)
                .font(.system(size: 15, weight: .medium, design: .rounded))
                .padding(16)
                .background(cardBackground)
        }
    }

    private var footerButton: some View {
        Button {
            if step == .title {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
                    step = .details
                }
            } else {
                save()
            }
        } label: {
            Text(footerButtonTitle)
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? Color.gray.opacity(0.28) : Color.blue.opacity(0.92))
                )
                .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
        .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 18)
        .background(.ultraThinMaterial)
    }

    private var visibleSuggestions: [EventSuggestion] {
        guard mode == .create else { return [] }
        let local = buildSuggestions(from: localEvents.filter { $0.isLocal && !$0.isDeleted }, source: .local)
        if local.count > 3 {
            return Array(local.prefix(7))
        }

        let localKeys = Set(local.map(\.id))
        let apple = buildSuggestions(from: appleHistory.filter { !$0.isDeleted }, source: .appleCalendar)
            .filter { !localKeys.contains($0.id.replacingOccurrences(of: "apple-", with: "local-")) }

        return Array((local + apple).prefix(7))
    }

    private func buildSuggestions(from events: [DayEvent], source: EventSuggestionSource) -> [EventSuggestion] {
        let calendar = Calendar.current
        let trimmedQuery = normalizedQuery
        let grouped = Dictionary(grouping: events) { normalizedTitle(for: $0.title) }

        return grouped.compactMap { key, events in
            guard !key.isEmpty else { return nil }
            guard trimmedQuery.isEmpty || key.hasPrefix(trimmedQuery) else { return nil }
            let sorted = events.sorted { lhs, rhs in
                lhs.startDate(on: lhs.date) > rhs.startDate(on: rhs.date)
            }
            guard let latest = sorted.first else { return nil }
            let draft = draft(for: latest)
            let score = suggestionScore(for: latest, count: events.count, query: trimmedQuery)
            let subtitle = suggestionSubtitle(for: latest, count: events.count, source: source, calendar: calendar)
            return EventSuggestion(
                id: "\(source == .local ? "local" : "apple")-\(key)",
                title: latest.title,
                subtitle: subtitle,
                draft: draft,
                source: source,
                score: score
            )
        }
        .sorted { lhs, rhs in
            if lhs.score != rhs.score {
                return lhs.score > rhs.score
            }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
    }

    private var normalizedQuery: String {
        normalizedTitle(for: title)
    }

    private func normalizedTitle(for text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private func draft(for event: DayEvent) -> AddEventDraft {
        let calendar = Calendar.current
        let targetDay = calendar.startOfDay(for: eventDate)
        let start = calendar.date(byAdding: .minute, value: event.startMinutes, to: targetDay) ?? targetDay
        let end = calendar.date(byAdding: .minute, value: max(event.durationMinutes, 0), to: start) ?? start
        return AddEventDraft(
            title: event.title,
            location: event.location ?? "",
            notes: event.detail ?? "",
            start: start,
            end: end,
            isAllDay: event.durationMinutes >= 24 * 60,
            calendarName: event.calendarName ?? event.category,
            repeatRule: nil,
            seriesID: event.seriesID
        )
    }

    private func suggestionScore(for event: DayEvent, count: Int, query: String) -> Int {
        let calendar = Calendar.current
        let referenceDate = combine(date: eventDate, time: eventTime)
        let targetStartMinutes = calendar.component(.hour, from: referenceDate) * 60 + calendar.component(.minute, from: referenceDate)
        let minuteDelta = abs(event.startMinutes - targetStartMinutes)
        let weekdayBonus = calendar.component(.weekday, from: event.date) == calendar.component(.weekday, from: eventDate) ? 90 : 0
        let prefixBonus = query.isEmpty ? 0 : 500
        let frequencyBonus = min(count * 22, 220)
        let timeBonus = max(0, 160 - minuteDelta / 4)
        let recencyDays = calendar.dateComponents([.day], from: calendar.startOfDay(for: event.date), to: calendar.startOfDay(for: Date())).day ?? 0
        let recencyBonus = max(0, 120 - max(recencyDays, 0))
        return prefixBonus + frequencyBonus + weekdayBonus + timeBonus + recencyBonus
    }

    private func suggestionSubtitle(for event: DayEvent, count: Int, source: EventSuggestionSource, calendar: Calendar) -> String {
        let weekday = calendar.weekdaySymbols[calendar.component(.weekday, from: event.date) - 1]
        let time = event.timeRange(on: event.date)
        let countText = count == 1 ? "1 time" : "\(count) times"
        let sourceText = source == .local ? "used \(countText)" : "from \(event.calendarName ?? event.category)"
        return "\(weekday) • \(time) • \(sourceText)"
    }

    private func normalizedRepeatRule(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let upper = raw.uppercased()
        if upper.contains("FREQ=DAILY") { return "Daily" }
        if upper.contains("FREQ=WEEKLY") { return "Weekly" }
        if upper.contains("FREQ=MONTHLY") { return "Monthly" }
        if upper.contains("FREQ=YEARLY") { return "Yearly" }
        if raw == "Daily" || raw == "Weekly" || raw == "Monthly" || raw == "Yearly" { return raw }
        return nil
    }

    private func applySuggestion(_ suggestion: EventSuggestion) {
        title = suggestion.draft.title
        location = suggestion.draft.location
        notes = suggestion.draft.notes
        eventDate = suggestion.draft.start
        eventTime = suggestion.draft.start
        endDate = suggestion.draft.end
        endTime = suggestion.draft.end
        isAllDay = suggestion.draft.isAllDay
        calendarName = suggestion.draft.calendarName
        repeatRule = "Never"
        durationOffsetMinutes = max(Int(suggestion.draft.end.timeIntervalSince(suggestion.draft.start) / 60), 0)
        withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
            step = .details
        }
    }

    private var sheetBackground: some View {
        LinearGradient(
            colors: colorScheme == .dark
                ? [Color.black, Color(red: 0.10, green: 0.12, blue: 0.18)]
                : [Color(red: 0.95, green: 0.97, blue: 1.0), Color(red: 0.90, green: 0.94, blue: 1.0)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 24, style: .continuous)
            .fill(Color.white.opacity(colorScheme == .dark ? 0.08 : 0.72))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(Color.white.opacity(colorScheme == .dark ? 0.12 : 0.45), lineWidth: 1)
            )
    }

    private var calendarOptionsList: [CalendarOption] {
        if !calendarOptions.isEmpty {
            return calendarOptions
        }
        return [
            CalendarOption(id: "fallback.personal", title: "Personal", color: .teal),
            CalendarOption(id: "fallback.work", title: "Work", color: .blue),
            CalendarOption(id: "fallback.school", title: "School", color: .purple)
        ]
    }

    private var calendarList: [String] {
        calendarOptionsList.map(\.title)
    }

    private var presetCalendarColors: [Color] {
        [.blue, .teal, .green, .mint, .yellow, .orange, .red, .pink, .purple]
    }

    private func row<Content: View>(label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
            Spacer()
            HStack(spacing: 8) {
                content()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
    }

    private func datePickerPill(selection: Binding<Date>, components: DatePickerComponents) -> some View {
        DatePicker("", selection: selection, displayedComponents: components)
            .labelsHidden()
            .datePickerStyle(.compact)
            .font(.system(size: 14, weight: .semibold, design: .rounded))
    }

    private func timePickerPill(selection: Binding<Date>) -> some View {
        DatePicker("", selection: selection, displayedComponents: .hourAndMinute)
            .labelsHidden()
            .datePickerStyle(.compact)
            .font(.system(size: 14, weight: .semibold, design: .rounded))
    }

    private func menuPill<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        Menu {
            content()
        } label: {
            Text(title)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(
                    Capsule().fill(Color.white.opacity(colorScheme == .dark ? 0.12 : 0.82))
                )
        }
        .buttonStyle(.plain)
    }

    private func combine(date: Date, time: Date) -> Date {
        let calendar = Calendar.current
        let dateComponents = calendar.dateComponents([.year, .month, .day], from: date)
        let timeComponents = calendar.dateComponents([.hour, .minute], from: time)
        var combined = DateComponents()
        combined.year = dateComponents.year
        combined.month = dateComponents.month
        combined.day = dateComponents.day
        combined.hour = timeComponents.hour
        combined.minute = timeComponents.minute
        return calendar.date(from: combined) ?? date
    }

    private func updateEndFromStart() {
        guard !isUpdatingDuration else { return }
        isUpdatingEnd = true
        let calendar = Calendar.current
        let start = combine(date: eventDate, time: eventTime)
        let end = calendar.date(byAdding: .minute, value: max(durationOffsetMinutes, 0), to: start) ?? start
        endDate = end
        endTime = end
        isUpdatingEnd = false
    }

    private func updateDurationFromEnd() {
        guard !isUpdatingEnd else { return }
        isUpdatingDuration = true
        let start = combine(date: eventDate, time: eventTime)
        let end = combine(date: endDate, time: endTime)
        durationOffsetMinutes = max(Int(end.timeIntervalSince(start) / 60), 0)
        isUpdatingDuration = false
    }

    private func save() {
        let duration = isAllDay ? 24 * 60 : durationOffsetMinutes
        let payload = AddEventPayload(
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            date: eventDate,
            time: eventTime,
            durationMinutes: duration,
            location: location.trimmingCharacters(in: .whitespacesAndNewlines),
            calendarName: calendarName,
            repeatRule: repeatRule == "Never" ? nil : repeatRule,
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines),
            calendarColor: calendarColor(for: calendarName),
            seriesID: initialDraft?.seriesID
        )
        onSave(payload)
        lastCalendarName = calendarName
        isPresented = false
    }

    private func advanceFromTitle() {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
            step = .details
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            titleFocused = true
        }
    }

    private func calendarColor(for name: String) -> Color {
        if let option = calendarOptionsList.first(where: { $0.title == name }) {
            return option.color
        }
        return .teal
    }

    private var headerTitle: String {
        switch (mode, step) {
        case (.create, .title):
            return "New Event"
        case (.create, .details):
            return "Event Details"
        case (.edit, _):
            return "Edit Event"
        }
    }

    private var headerSubtitle: String {
        switch (mode, step) {
        case (.create, .title):
            return "Start with a title or pick a suggestion"
        case (.create, .details):
            return "Set the time and details"
        case (.edit, _):
            return "Update the time and details"
        }
    }

    private var footerButtonTitle: String {
        switch (mode, step) {
        case (.create, .title):
            return "Next"
        case (.create, .details):
            return "Add Event"
        case (.edit, _):
            return "Save Changes"
        }
    }
}

private struct AddEventCard: View {
    let date: Date
    let calendarOptions: [CalendarOption]
    let initialDraft: AddEventDraft?
    let showsBackdrop: Bool
    @Binding var isPresented: Bool
    let onSave: (AddEventPayload) -> Void
    let onCreateCalendar: (String, Color) -> String

    @State private var title = ""
    @State private var location = ""
    @State private var eventDate: Date
    @State private var eventTime: Date
    @State private var endDate: Date
    @State private var endTime: Date
    @State private var calendarName = "Personal"
    @State private var repeatRule = "Never"
    @State private var notes = ""
    @State private var isAllDay = false
    @State private var isUpdatingEnd = false
    @State private var isUpdatingDuration = false
    @State private var durationOffsetMinutes = 60
    @State private var showingNewCalendar = false
    @State private var showingCalendarPicker = false
    @State private var newCalendarName = ""
    @State private var newCalendarColorIndex = 0

    @AppStorage("lastCalendarName") private var lastCalendarName: String = ""

    @FocusState private var titleFocused: Bool
    @Environment(\.colorScheme) private var colorScheme

    init(date: Date, calendarOptions: [CalendarOption], initialDraft: AddEventDraft? = nil, showsBackdrop: Bool = true, isPresented: Binding<Bool>, onSave: @escaping (AddEventPayload) -> Void, onCreateCalendar: @escaping (String, Color) -> String) {
        self.date = date
        self.calendarOptions = calendarOptions
        self.initialDraft = initialDraft
        self.showsBackdrop = showsBackdrop
        self._isPresented = isPresented
        self.onSave = onSave
        self.onCreateCalendar = onCreateCalendar
        let now = Date()
        let calendar = Calendar.current
        let nextHour = calendar.nextDate(after: now, matching: DateComponents(minute: 0, second: 0), matchingPolicy: .nextTime) ?? now
        let baseDay = calendar.startOfDay(for: date)
        let timeComponents = calendar.dateComponents([.hour, .minute], from: nextHour)
        let start = calendar.date(bySettingHour: timeComponents.hour ?? 9, minute: timeComponents.minute ?? 0, second: 0, of: baseDay) ?? baseDay
        let end = calendar.date(byAdding: .hour, value: 1, to: start) ?? start
        _eventDate = State(initialValue: initialDraft?.start ?? start)
        _eventTime = State(initialValue: initialDraft?.start ?? start)
        _endDate = State(initialValue: initialDraft?.end ?? end)
        _endTime = State(initialValue: initialDraft?.end ?? end)
        _title = State(initialValue: initialDraft?.title ?? "")
        _location = State(initialValue: initialDraft?.location ?? "")
        _notes = State(initialValue: initialDraft?.notes ?? "")
        _isAllDay = State(initialValue: initialDraft?.isAllDay ?? false)
        _calendarName = State(initialValue: initialDraft?.calendarName ?? "Personal")
        _repeatRule = State(initialValue: initialDraft?.repeatRule ?? "Never")
        _durationOffsetMinutes = State(
            initialValue: max(Int((initialDraft?.end.timeIntervalSince(initialDraft?.start ?? start) ?? 3600) / 60), 0)
        )
    }

    var body: some View {
        ZStack {
            if showsBackdrop {
                Rectangle()
                    .fill(Color.black.opacity(0.3))
                    .ignoresSafeArea(.all)
                    .ignoresSafeArea(.keyboard, edges: .bottom)
                    .onTapGesture { isPresented = false }
            }

            VStack(spacing: 18) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("New Event")
                            .font(.system(size: 21, weight: .semibold, design: .rounded))
                        Text("Add details quickly")
                            .font(.system(size: 13, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(action: { isPresented = false }) {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.secondary)
                            .padding(8)
                            .background(Circle().fill(Color.white.opacity(0.2)))
                    }
                    .buttonStyle(.plain)
                }

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 14) {
                        VStack(spacing: 12) {
                            TextField("Title", text: $title)
                                .font(.system(size: 17, weight: .semibold, design: .rounded))
                                .padding(.horizontal, 16)
                                .padding(.vertical, 12)
                                .focused($titleFocused)
                                .background(fieldBackground)
                                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                            TextField("Location", text: $location)
                                .font(.system(size: 14, weight: .medium, design: .rounded))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                .background(fieldBackground)
                                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        }

                        VStack(spacing: 0) {
                            row(label: "All-day") {
                                Toggle("", isOn: $isAllDay)
                                    .labelsHidden()
                                    .toggleStyle(SwitchToggleStyle(tint: .blue))
                            }
                            Divider()
                            row(label: "Starts") {
                                datePickerPill(selection: $eventDate, components: .date)
                                if !isAllDay {
                                    timePickerPill(selection: $eventTime)
                                }
                            }
                            Divider()
                            row(label: "Ends") {
                                datePickerPill(selection: $endDate, components: .date)
                                if !isAllDay {
                                    timePickerPill(selection: $endTime)
                                }
                            }
                            Divider()
                            row(label: "Repeat") {
                                menuPill(title: repeatRule) {
                                    Picker("Repeat", selection: $repeatRule) {
                                        ForEach(["Never", "Daily", "Weekly", "Monthly"], id: \.self) { rule in
                                            Text(rule).tag(rule)
                                        }
                                    }
                                }
                            }
                            Divider()
                            row(label: "Calendar") {
                                Button {
                                    titleFocused = false
                                    showingCalendarPicker = true
                                } label: {
                                    HStack(spacing: 8) {
                                        Circle()
                                            .fill(calendarColor(for: calendarName))
                                            .frame(width: 10, height: 10)
                                        Text(calendarName)
                                    }
                                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(
                                        Capsule().fill(Color.white.opacity(colorScheme == .dark ? 0.12 : 0.82))
                                    )
                                }
                                .buttonStyle(.plain)
                                Button(action: {
                                    titleFocused = false
                                    showingNewCalendar = true
                                }) {
                                    Image(systemName: "plus.circle.fill")
                                        .font(.system(size: 14, weight: .semibold))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .background(fieldBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .glassEffect(.regular, in: .rect(cornerRadius: 18))

                        fieldGroup(title: "Notes", systemImage: "note.text") {
                            textField(title: "Optional notes", text: $notes)
                        }
                    }
                }

                Button(action: save) {
                    Label("Add Event", systemImage: "plus.circle.fill")
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(Color.blue.opacity(0.9))
                        )
                        .foregroundColor(.white)
                }
                .buttonStyle(.plain)
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(20)
            .frame(maxWidth: 520)
            .background(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: 28, style: .continuous)
                            .stroke(Color.white.opacity(colorScheme == .dark ? 0.2 : 0.35), lineWidth: 1)
                    )
            )
            .glassEffect(.regular, in: .rect(cornerRadius: 28))
            .padding(.horizontal, 24)
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                titleFocused = true
            }
            if calendarList.contains(lastCalendarName) {
                calendarName = lastCalendarName
            } else if let preferred = calendarList.first(where: { $0.lowercased() == "calendar" }) {
                calendarName = preferred
            } else if let first = calendarList.first {
                calendarName = first
            }
        }
        .sheet(isPresented: $showingNewCalendar) {
            NewCalendarSheet(
                name: $newCalendarName,
                selectedIndex: $newCalendarColorIndex,
                colors: presetCalendarColors
            ) { name, color in
                calendarName = onCreateCalendar(name, color)
                newCalendarName = ""
                newCalendarColorIndex = 0
                showingNewCalendar = false
            }
        }
        .sheet(isPresented: $showingCalendarPicker) {
            CalendarSelectionSheet(
                options: calendarOptionsList,
                selectedCalendarName: $calendarName
            )
        }
        .onChange(of: eventDate) { _, _ in
            updateEndFromStart()
        }
        .onChange(of: eventTime) { _, _ in
            updateEndFromStart()
        }
        .onChange(of: endDate) { _, _ in
            updateDurationFromEnd()
        }
        .onChange(of: endTime) { _, _ in
            updateDurationFromEnd()
        }
        .onChange(of: isAllDay) { _, newValue in
            if newValue {
                endDate = eventDate
            } else {
                updateEndFromStart()
            }
        }
    }

    private var fieldBackground: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Color.white.opacity(colorScheme == .dark ? 0.08 : 0.6))
    }

    private func fieldGroup<Content: View>(title: String, systemImage: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: systemImage)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)

                Text(title)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
            }

            content()
        }
    }

    private func quickChip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(colorScheme == .dark ? .white : .black)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    Capsule()
                        .fill(Color.white.opacity(colorScheme == .dark ? 0.12 : 0.7))
                )
        }
        .buttonStyle(.plain)
    }

    private func textField(title: String, text: Binding<String>) -> some View {
        TextField(title, text: text)
            .font(.system(size: 14, weight: .medium, design: .rounded))
            .padding(12)
            .background(fieldBackground)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var calendarOptionsList: [CalendarOption] {
        if !calendarOptions.isEmpty {
            return calendarOptions
        }
        return [
            CalendarOption(id: "fallback.personal", title: "Personal", color: .teal),
            CalendarOption(id: "fallback.work", title: "Work", color: .blue),
            CalendarOption(id: "fallback.school", title: "School", color: .purple)
        ]
    }

    private var calendarList: [String] {
        calendarOptionsList.map(\.title)
    }

    private var presetCalendarColors: [Color] {
        [
            .blue,
            .teal,
            .green,
            .yellow,
            .orange,
            .red,
            .pink,
            .purple
        ]
    }

    private func row<Content: View>(label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(.primary)
            Spacer()
            HStack(spacing: 8) {
                content()
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func datePickerPill(selection: Binding<Date>, components: DatePickerComponents) -> some View {
        DatePicker("", selection: selection, displayedComponents: components)
            .labelsHidden()
            .datePickerStyle(.compact)
            .font(.system(size: 14, weight: .semibold, design: .rounded))
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            .simultaneousGesture(TapGesture().onEnded {
                titleFocused = false
            })
    }

    private func timePickerPill(selection: Binding<Date>) -> some View {
        DatePicker("", selection: selection, displayedComponents: .hourAndMinute)
            .labelsHidden()
            .datePickerStyle(.compact)
            .font(.system(size: 14, weight: .semibold, design: .rounded))
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            .simultaneousGesture(TapGesture().onEnded {
                titleFocused = false
            })
    }

    private func menuPill<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        Menu {
            content()
        } label: {
            Text(title)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    Capsule().fill(Color.white.opacity(colorScheme == .dark ? 0.12 : 0.75))
                )
        }
        .buttonStyle(.plain)
        .simultaneousGesture(TapGesture().onEnded {
            titleFocused = false
        })
    }

    private func updateEndFromStart() {
        guard !isUpdatingDuration else { return }
        isUpdatingEnd = true
        let calendar = Calendar.current
        let start = combine(date: eventDate, time: eventTime)
        let end = calendar.date(byAdding: .minute, value: max(durationOffsetMinutes, 0), to: start) ?? start
        endDate = end
        endTime = end
        isUpdatingEnd = false
    }

    private func updateDurationFromEnd() {
        guard !isUpdatingEnd else { return }
        isUpdatingDuration = true
        let start = combine(date: eventDate, time: eventTime)
        let end = combine(date: endDate, time: endTime)
        durationOffsetMinutes = max(Int(end.timeIntervalSince(start) / 60), 0)
        isUpdatingDuration = false
    }

    private func combine(date: Date, time: Date) -> Date {
        let calendar = Calendar.current
        let dateComponents = calendar.dateComponents([.year, .month, .day], from: date)
        let timeComponents = calendar.dateComponents([.hour, .minute], from: time)
        var combined = DateComponents()
        combined.year = dateComponents.year
        combined.month = dateComponents.month
        combined.day = dateComponents.day
        combined.hour = timeComponents.hour
        combined.minute = timeComponents.minute
        return calendar.date(from: combined) ?? date
    }

    private func save() {
        let duration = isAllDay ? 24 * 60 : durationOffsetMinutes
        let payload = AddEventPayload(
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            date: eventDate,
            time: eventTime,
            durationMinutes: duration,
            location: location.trimmingCharacters(in: .whitespacesAndNewlines),
            calendarName: calendarName,
            repeatRule: repeatRule == "Never" ? nil : repeatRule,
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines),
            calendarColor: calendarColor(for: calendarName),
            seriesID: initialDraft?.seriesID
        )
        onSave(payload)
        isPresented = false
        lastCalendarName = calendarName
        title = ""
        location = ""
        notes = ""
    }

    private func calendarColor(for name: String) -> Color {
        if let option = calendarOptionsList.first(where: { $0.title == name }) {
            return option.color
        }
        return Color.teal
    }

    private func durationMinutesFromEnd() -> Int {
        let start = combine(date: eventDate, time: eventTime)
        let end = combine(date: endDate, time: endTime)
        return max(Int(end.timeIntervalSince(start) / 60), 0)
    }
}

struct CalendarSelectionSheet: View {
    let options: [CalendarOption]
    @Binding var selectedCalendarName: String
    @Environment(\.dismiss) private var dismiss

    private var customCalendars: [CalendarOption] {
        options.filter { $0.id.hasPrefix("custom-") }
    }

    private var appleCalendars: [CalendarOption] {
        options.filter { !$0.id.hasPrefix("custom-") }
    }

    var body: some View {
        NavigationStack {
            List {
                if !customCalendars.isEmpty {
                    Section("ClearDay") {
                        ForEach(customCalendars) { option in
                            calendarRow(option)
                        }
                    }
                }

                if !appleCalendars.isEmpty {
                    Section("Apple Calendar") {
                        ForEach(appleCalendars) { option in
                            calendarRow(option)
                        }
                    }
                }
            }
            .navigationTitle("Choose Calendar")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }

    private func calendarRow(_ option: CalendarOption) -> some View {
        Button {
            selectedCalendarName = option.title
            dismiss()
        } label: {
            HStack(spacing: 14) {
                Circle()
                    .fill(option.color)
                    .frame(width: 12, height: 12)

                Text(option.title)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.primary)

                Spacer()

                if selectedCalendarName == option.title {
                    Image(systemName: "checkmark")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.primary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct NewCalendarSheet: View {
    @Binding var name: String
    @Binding var selectedIndex: Int
    let colors: [Color]
    let onSave: (String, Color) -> Void
    @State private var customColor = Color.blue
    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("Calendar name", text: $name)
                }

                Section("Color") {
                    VStack(spacing: 14) {
                        ForEach(0..<2, id: \.self) { row in
                            HStack(spacing: 16) {
                                ForEach(indicesForRow(row), id: \.self) { index in
                                    colorButton(index: index)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .center)
                        }
                    }.padding(.vertical, 4)
                }
            }
            .navigationTitle("New Calendar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .presentationDetents([.medium])
            .presentationDragIndicator(.visible)
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let color = colors.indices.contains(selectedIndex) ? colors[selectedIndex] : customColor
        onSave(trimmed, color)
    }

    private func indicesForRow(_ row: Int) -> [Int] {
        if row == 0 {
            return Array(colors.indices.prefix(5))
        }
        return Array(colors.indices.dropFirst(5).prefix(4)) + [colors.count]
    }

    @ViewBuilder
    private func colorButton(index: Int) -> some View {
        if index == colors.count {
            ColorPicker("", selection: $customColor, supportsOpacity: false)
                .labelsHidden()
                .onChange(of: customColor) { _, _ in
                    selectedIndex = colors.count
                }
                .frame(width: 44, height: 44)
                .background(
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [.red, .orange, .yellow, .green, .blue, .purple],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                )
                .overlay(
                    Circle()
                        .stroke(Color.primary.opacity(selectedIndex == colors.count ? 0.9 : 0.18), lineWidth: selectedIndex == colors.count ? 3 : 1)
                )
        } else {
            Button {
                selectedIndex = index
            } label: {
                Circle()
                    .fill(colors[index])
                    .frame(width: 44, height: 44)
                    .overlay(
                        Circle()
                            .stroke(Color.primary.opacity(selectedIndex == index ? 0.9 : 0.18), lineWidth: selectedIndex == index ? 3 : 1)
                    )
            }
            .buttonStyle(.plain)
        }
    }
}

private enum EventEditScope {
    case single
    case future
}

private struct EventDetailCard: View {
    let event: DayEvent
    let date: Date
    let canEdit: Bool
    let onClose: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            Color.black.opacity(0.18)
                .ignoresSafeArea()
                .onTapGesture { onClose() }

            VStack(spacing: 16) {
                HStack(alignment: .top) {
                    Circle()
                        .fill(event.color)
                        .frame(width: 12, height: 12)
                        .padding(.top, 6)

                    VStack(alignment: .leading, spacing: 6) {
                        Text(event.title)
                            .font(.system(size: 22, weight: .semibold, design: .rounded))
                        Text(event.timeRange(on: date))
                            .font(.system(size: 14, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.secondary)
                            .padding(8)
                            .background(Circle().fill(Color.white.opacity(0.2)))
                    }
                    .buttonStyle(.plain)
                }

                VStack(alignment: .leading, spacing: 14) {
                    detailRow(icon: "calendar", label: "Calendar", value: event.calendarName ?? event.category, accent: event.color)

                    if let location = event.location, !location.isEmpty {
                        detailRow(icon: "mappin.and.ellipse", label: "Location", value: location, accent: .gray)
                    }

                    if let repeatRule = event.repeatRule {
                        detailRow(icon: "repeat", label: "Repeat", value: humanReadableRepeatRule(repeatRule), accent: .gray)
                    }

                    if let notes = event.detail, !notes.isEmpty {
                        detailRow(icon: "note.text", label: "Notes", value: notes, accent: .gray)
                    }

                    if !canEdit {
                        Text(event.calendarName == "Tasks" ? "Linked to task due date" : "Synced from Calendar")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                }

                HStack(spacing: 12) {
                    Button(action: onEdit) {
                        Label("Edit", systemImage: "pencil")
                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(canEdit ? Color.white.opacity(colorScheme == .dark ? 0.1 : 0.6) : Color.gray.opacity(0.2))
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(!canEdit)

                    Button(action: onDelete) {
                        Label("Delete", systemImage: "trash")
                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(canEdit ? Color.red.opacity(0.8) : Color.gray.opacity(0.2))
                            )
                            .foregroundColor(canEdit ? .white : .secondary)
                    }
                    .buttonStyle(.plain)
                    .disabled(!canEdit)
                }
            }
            .padding(20)
            .frame(maxWidth: 520)
            .background(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: 28, style: .continuous)
                            .stroke(Color.white.opacity(colorScheme == .dark ? 0.2 : 0.35), lineWidth: 1)
                    )
            )
            .glassEffect(.regular, in: .rect(cornerRadius: 28))
            .padding(.horizontal, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func detailRow(icon: String, label: String, value: String, accent: Color) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(accent.opacity(0.9))
                .frame(width: 20, height: 20)

            VStack(alignment: .leading, spacing: 4) {
                Text(label)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.system(size: 15, weight: .medium, design: .rounded))
                    .foregroundStyle(.primary)
            }
        }
    }

    private func humanReadableRepeatRule(_ raw: String) -> String {
        let upper = raw.uppercased()
        let interval = parseRepeatInterval(from: upper)
        if upper.contains("FREQ=DAILY") {
            return interval == 1 ? "Every day" : "Every \(interval) days"
        }
        if upper.contains("FREQ=WEEKLY") {
            return interval == 1 ? "Every week" : "Every \(interval) weeks"
        }
        if upper.contains("FREQ=MONTHLY") {
            return interval == 1 ? "Every month" : "Every \(interval) months"
        }
        if upper.contains("FREQ=YEARLY") {
            return interval == 1 ? "Every year" : "Every \(interval) years"
        }
        return "Custom"
    }

    private func parseRepeatInterval(from raw: String) -> Int {
        guard let range = raw.range(of: "INTERVAL=") else { return 1 }
        let substring = raw[range.upperBound...]
        let digits = substring.prefix { $0.isNumber }
        return Int(digits) ?? 1
    }
}

private struct AllDayPillStack: View {
    let events: [DayEvent]
    let onTap: (DayEvent) -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 8) {
            ForEach(events.prefix(3)) { event in
                Button(action: { onTap(event) }) {
                    HStack(alignment: .top, spacing: 10) {
                        Circle()
                            .fill(event.color)
                            .frame(width: 8, height: 8)
                            .padding(.top, 6)

                        VStack(alignment: .leading, spacing: 4) {
                            Text(event.title)
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                                .foregroundStyle(colorScheme == .dark ? Color.white : Color.black)
                                .lineLimit(2)

                            if let location = event.location, !location.isEmpty {
                                Text(location)
                                    .font(.system(size: 12, weight: .medium, design: .rounded))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }

                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(event.color.opacity(colorScheme == .dark ? 0.35 : 0.28))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(event.color.opacity(colorScheme == .dark ? 0.7 : 0.6), lineWidth: 1.5)
                    )
                    .glassEffect(.regular, in: .rect(cornerRadius: 16))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private struct PriorityMenuCard: View {
    let onSelect: (Task.Priority) -> Void

    var body: some View {
        VStack(spacing: 12) {
            MenuRow(
                title: "High priority",
                icon: "exclamationmark.circle.fill",
                color: Task.Priority.high.themeColor,
                action: { onSelect(.high) }
            )
            MenuRow(
                title: "Medium priority",
                icon: "bolt.circle.fill",
                color: Task.Priority.important.themeColor,
                action: { onSelect(.important) }
            )
            MenuRow(
                title: "Low priority",
                icon: "leaf.circle.fill",
                color: Task.Priority.nice.themeColor,
                action: { onSelect(.nice) }
            )
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .fixedSize(horizontal: false, vertical: true)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(Color.white.opacity(0.35), lineWidth: 1)
                )
        )
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
        .shadow(color: Color.black.opacity(0.2), radius: 18, x: 0, y: 8)
    }
}

private struct MenuRow: View {
    let title: String
    let icon: String
    let color: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(color)

                Text(title)
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.primary)

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.secondary)
            }
            .padding(.vertical, 16)
            .padding(.horizontal, 16)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.white.opacity(0.32))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.white.opacity(0.3), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}


#Preview {
    ContentView()
        .environmentObject(WatchSyncManager())
}
