//
//  ContentView.swift
//  ClearDay Watch App
//
//  Created by Sugar on 21/02/2026.
//

import SwiftUI
import Combine
import WatchConnectivity
import Foundation

struct ContentView: View {
    @StateObject private var store = WatchAppGroupStore()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    if store.isPremiumUnlocked {
                        NavigationLink {
                            WatchCalendarView(store: store)
                        } label: {
                            WatchCard(
                                title: "Calendar",
                                caption: calendarCaption
                            )
                        }
                        .buttonStyle(.plain)

                        NavigationLink {
                            WatchTasksView(store: store)
                        } label: {
                            WatchCard(
                                title: "To-Do List",
                                caption: tasksCaption
                            )
                        }
                        .buttonStyle(.plain)

                        WatchStatusView(
                            status: store.statusText,
                            isError: store.isStatusError,
                            lastUpdated: store.lastSyncDate
                        )
                    } else {
                        WatchPremiumLockView()
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 8)
                .padding(.bottom, 12)
            }
            .navigationTitle("ClearDay")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await store.refresh() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel("Refresh")
                }
            }
            .task {
                await store.refresh()
            }
        }
    }

    private var calendarCaption: String {
        if store.isSyncing {
            return "Syncing…"
        }
        if let current = store.currentEvent {
            return "Now: \(current.title)"
        }
        if store.remainingEventsTodayCount == 0 {
            return "No events today"
        }
        return "\(store.remainingEventsTodayCount) events today"
    }

    private var tasksCaption: String {
        if store.isSyncing {
            return "Syncing…"
        }
        let remaining = store.remainingTasksCount
        if remaining == 0 {
            return "All done today"
        }
        return "\(remaining) tasks today"
    }
}

private struct WatchPremiumLockView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: "lock.circle.fill")
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(.primary)

            Text("Upgrade on your iPhone")
                .font(.system(size: 18, weight: .semibold))

            Text("Unlock sync, the Apple Watch app, and custom app icons with the one-time upgrade in ClearDay on your phone.")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.white.opacity(0.12))
        )
    }
}

private struct WatchCard: View {
    let title: String
    let caption: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 16, weight: .semibold))
            Text(caption)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white.opacity(0.12))
        )
    }
}

private struct WatchCalendarView: View {
    @ObservedObject var store: WatchAppGroupStore
    @State private var selectedEventId: UUID? = nil

    var body: some View {
        Group {
            if store.events.isEmpty {
                WatchNoPlansView(message: "No more events today.")
            } else {
                TabView(selection: $selectedEventId) {
                    ForEach(store.events) { event in
                        WatchEventCard(event: event)
                            .tag(event.id)
                    }
                }
                .tabViewStyle(.carousel)
            }
        }
        .onAppear {
            store.applyCachedPayloadIfNeeded()
        }
        .onAppear {
            updateSelectionIfNeeded()
        }
        .onChange(of: store.events.count) { _, _ in
            updateSelectionIfNeeded()
        }
    }

    private func updateSelectionIfNeeded() {
        guard !store.events.isEmpty else { return }
        if let current = store.currentEvent {
            selectedEventId = current.id
            return
        }
        if selectedEventId == nil || !store.events.contains(where: { $0.id == selectedEventId }) {
            selectedEventId = store.events.first?.id
        }
    }
}

private struct WatchEventCard: View {
    let event: WatchEvent

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(event.title)
                .font(.system(size: 20, weight: .semibold))
                .lineLimit(2)

            if let location = event.location, !location.isEmpty {
                Label(location, systemImage: "mappin.and.ellipse")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
            }

            if !event.isToday {
                Text(event.dayLabel)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
            }

            Text(event.timeRangeLabel)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)

            if let calendarName = event.calendarName, !calendarName.isEmpty {
                Text(calendarName)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(14)
    }
}

private struct WatchNoPlansView: View {
    let message: String

    var body: some View {
        VStack(spacing: 8) {
            Text("No plans")
                .font(.system(size: 18, weight: .semibold))
            Text(message)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(12)
    }
}

private struct WatchTasksView: View {
    @ObservedObject var store: WatchAppGroupStore

    var body: some View {
        if store.orderedTasks.isEmpty {
            WatchNoPlansView(message: "There are no tasks.")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
            if !highTasks.isEmpty {
                Section(header: Text("High priority")) {
                    ForEach(highTasks) { task in
                        WatchTaskRow(task: task) {
                            store.toggle(task)
                        }
                    }
                }
            }

            if !mediumTasks.isEmpty {
                Section(header: Text("Medium priority")) {
                    ForEach(mediumTasks) { task in
                        WatchTaskRow(task: task) {
                            store.toggle(task)
                        }
                    }
                }
            }

            if !lowTasks.isEmpty {
                Section(header: Text("Low priority")) {
                    ForEach(lowTasks) { task in
                        WatchTaskRow(task: task) {
                            store.toggle(task)
                        }
                    }
                }
            }
            }
            .listStyle(.plain)
            .onAppear {
                store.applyCachedPayloadIfNeeded()
            }
            .onDisappear {
                store.endTaskSession()
            }
        }
    }

    private var highTasks: [WatchTask] {
        store.orderedTasks.filter { $0.priority == "high" }
    }

    private var mediumTasks: [WatchTask] {
        store.orderedTasks.filter { $0.priority == "important" }
    }

    private var lowTasks: [WatchTask] {
        store.orderedTasks.filter { $0.priority == "nice" }
    }
}

private struct WatchTaskRow: View {
    let task: WatchTask
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 8) {
                Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(task.isCompleted ? .green : .primary)
                Text(task.title)
                    .font(.system(size: 14, weight: .medium))
                    .lineLimit(2)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
    }
}

private struct WatchStatusView: View {
    let status: String
    let isError: Bool
    let lastUpdated: Date?

    var body: some View {
        VStack(spacing: 2) {
            Text(status)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isError ? Color.red : Color.green)

            if let lastUpdated {
                Text(timeLabel(for: lastUpdated))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.top, 4)
    }

    private func timeLabel(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return "Updated \(formatter.string(from: date))"
    }
}

@MainActor
final class WatchAppGroupStore: NSObject, ObservableObject, WCSessionDelegate {
    @Published private(set) var tasks: [WatchTask] = []
    @Published private(set) var events: [WatchEvent] = []
    @Published private(set) var isPremiumUnlocked = false
    @Published private(set) var isSyncing: Bool = false
    @Published private(set) var lastErrorText: String? = nil
    @Published private(set) var lastSyncDate: Date? = nil
    @Published private(set) var isConnected: Bool = false
    @Published private(set) var lastStatus: String = ""
    private var hasReceivedPayload = false
    private let cachedPayloadKey = "WatchSync.cachedPayload.v1"

    private let appGroupID = "group.com.jgarrett.clearday.shared"
    private let taskSnapshotKey = "WidgetSharedStore.taskSnapshot.v1"
    private let taskSnapshotUpdatedKey = "WidgetSharedStore.taskSnapshot.updated.v1"
    private let calendarSnapshotKey = "WidgetSharedStore.calendarSnapshot.v1"
    private let calendarSnapshotUpdatedKey = "WidgetSharedStore.calendarSnapshot.updated.v1"
    private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()
    private var recentCompletionTimes: [UUID: Date] = [:]
    private var sessionCompletedIds: Set<UUID> = []
    private var sharedDefaults: UserDefaults? {
        UserDefaults(suiteName: appGroupID)
    }

    override init() {
        super.init()
        activateSessionIfNeeded()
        applyCachedPayloadIfNeeded()
    }

    private func activateSessionIfNeeded() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        if session.activationState != .activated {
            session.activate()
        }
    }

    private func requestSync() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.isReachable else { return }
        session.sendMessage(["requestSync": true], replyHandler: { [weak self] reply in
            DispatchQueue.main.async {
                self?.applyPayloadFromContext(reply)
            }
        }, errorHandler: { [weak self] _ in
            DispatchQueue.main.async {
                self?.lastStatus = "Sync request failed"
            }
        })
    }

    private func sendTickUpdate(_ task: WatchTask) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        let syncTask = WatchSyncTask(
            id: task.id,
            title: task.title,
            priority: task.priority,
            isCompleted: task.isCompleted,
            date: task.date,
            createdAt: task.createdAt,
            updatedAt: task.updatedAt,
            dueDate: task.dueDate,
            isDeleted: task.isDeleted
        )
        guard let data = try? encoder.encode(syncTask) else { return }
        if session.isReachable {
            session.sendMessage(["tickTask": data], replyHandler: nil, errorHandler: nil)
        } else {
            session.transferUserInfo(["tickTask": data])
        }
        try? session.updateApplicationContext(["tickTask": data])
    }

    @MainActor
    private func applyPayload(_ payload: WatchSyncPayload) {
        hasReceivedPayload = true
        isPremiumUnlocked = payload.isPremiumUnlocked
        guard payload.isPremiumUnlocked else {
            tasks = []
            events = []
            lastSyncDate = Date()
            isConnected = true
            cachePayload(payload)
            return
        }
        if let snapshot = payload.taskSnapshot {
            let today = Calendar.current.startOfDay(for: Date())
            let incoming = snapshot.tasks
                .filter { !$0.isDeleted && Calendar.current.isDate($0.date, inSameDayAs: today) }
                .map { WatchTask(sync: $0) }

            let localById = Dictionary(uniqueKeysWithValues: tasks.map { ($0.id, $0) })
            let merged = incoming.map { remote in
                if let local = localById[remote.id], local.updatedAt > remote.updatedAt {
                    return local
                }
                return remote
            }
            tasks = merged
            lastSyncDate = Date()
            isConnected = true
        }
        if let snapshot = payload.calendarSnapshot {
            let now = Date()
            events = snapshot.events
                .map { WatchEvent(widgetEvent: WidgetEvent(from: $0)) }
                .filter { $0.endDate > now }
                .sorted { $0.startDate < $1.startDate }
            lastSyncDate = Date()
            isConnected = true
        }
        cachePayload(payload)
    }

    private func cachePayload(_ payload: WatchSyncPayload) {
        guard let data = try? encoder.encode(payload) else { return }
        UserDefaults.standard.set(data, forKey: cachedPayloadKey)
    }

    func applyCachedPayloadIfNeeded() {
        guard !hasReceivedPayload,
              let data = UserDefaults.standard.data(forKey: cachedPayloadKey),
              let payload = try? decoder.decode(WatchSyncPayload.self, from: data) else { return }
        applyPayload(payload)
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        if activationState == .activated {
            requestSync()
        }
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String : Any]) {
        DispatchQueue.main.async { [weak self] in
            self?.applyPayloadFromContext(applicationContext)
        }
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String : Any] = [:]) {
        DispatchQueue.main.async { [weak self] in
            self?.applyPayloadFromContext(userInfo)
        }
    }

    private func applyPayloadFromContext(_ context: [String: Any]) {
        guard let data = context["watchSyncPayload"] as? Data,
              let payload = try? decoder.decode(WatchSyncPayload.self, from: data) else { return }
        applyPayload(payload)
    }

    var remainingEventsTodayCount: Int {
        let now = Date()
        let today = Calendar.current.startOfDay(for: now)
        return events.filter {
            Calendar.current.isDate($0.date, inSameDayAs: today) && $0.endDate > now
        }.count
    }

    var currentEvent: WatchEvent? {
        events.first(where: { $0.isCurrent })
    }

    var remainingTasksCount: Int {
        orderedTasks.filter { !$0.isCompleted || sessionCompletedIds.contains($0.id) }.count
    }

    var orderedTasks: [WatchTask] {
        let today = Calendar.current.startOfDay(for: Date())
        let visibleTasks = tasks.filter { !$0.isCompleted || sessionCompletedIds.contains($0.id) }
        return visibleTasks.sorted { lhs, rhs in
            let leftCompleted = lhs.isCompleted && !isRecentlyCompleted(lhs)
            let rightCompleted = rhs.isCompleted && !isRecentlyCompleted(rhs)
            if leftCompleted != rightCompleted {
                return !leftCompleted
            }
            let leftScore = priorityScore(for: lhs, on: today)
            let rightScore = priorityScore(for: rhs, on: today)
            if leftScore != rightScore {
                return leftScore > rightScore
            }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
    }

    func refresh() async {
        guard !isSyncing else { return }
        isSyncing = true
        lastErrorText = nil
        defer { isSyncing = false }

        guard isPremiumUnlocked else {
            tasks = []
            events = []
            requestSync()
            return
        }

        if let defaults = sharedDefaults {
            defaults.synchronize()
            let taskData = defaults.data(forKey: taskSnapshotKey)
            let calendarData = defaults.data(forKey: calendarSnapshotKey)
            let taskUpdated = defaults.double(forKey: taskSnapshotUpdatedKey)
            let calendarUpdated = defaults.double(forKey: calendarSnapshotUpdatedKey)
            let hasTaskSnapshot = taskData != nil
            let hasCalendarSnapshot = calendarData != nil

            if let taskData, let snapshot = try? decoder.decode(WidgetTaskSnapshot.self, from: taskData) {
                let today = Calendar.current.startOfDay(for: Date())
                let snapshotDay = Calendar.current.startOfDay(for: snapshot.date)
                let mappedTasks = snapshot.tasks.map { widgetTask in
                    WatchTask(
                        id: widgetTask.id,
                        title: widgetTask.title,
                        priority: widgetTask.priority,
                        isCompleted: widgetTask.isCompleted,
                        date: snapshotDay,
                        createdAt: Date(),
                        updatedAt: Date(),
                        dueDate: widgetTask.dueDate,
                        isDeleted: false
                    )
                }
                if Calendar.current.isDate(snapshotDay, inSameDayAs: today) {
                    if !mappedTasks.isEmpty || tasks.isEmpty {
                        tasks = mappedTasks
                    }
                }
                if taskUpdated > 0 {
                    lastSyncDate = Date(timeIntervalSince1970: taskUpdated)
                }
            }

            if let calendarData, let snapshot = try? decoder.decode(WidgetCalendarSnapshot.self, from: calendarData) {
                let now = Date()
                let mappedEvents = snapshot.events
                    .map { WatchEvent(widgetEvent: $0) }
                    .filter { $0.endDate > now }
                    .sorted { $0.startMinutes < $1.startMinutes }
                if !mappedEvents.isEmpty || events.isEmpty {
                    events = mappedEvents
                }
                if calendarUpdated > 0 {
                    lastSyncDate = Date(timeIntervalSince1970: calendarUpdated)
                }
            }

            if hasTaskSnapshot || hasCalendarSnapshot {
                isConnected = true
            }
        }

        applyCachedPayloadIfNeeded()
        requestSync()
    }

    var statusText: String {
        if !isPremiumUnlocked {
            return "Upgrade required"
        }
        if isSyncing {
            return "Syncing…"
        }
        if let lastErrorText {
            return lastErrorText
        }
        if WCSession.isSupported(), !WCSession.default.isReachable {
            return "Offline"
        }
        if isConnected {
            return "Connected"
        }
        return "Not connected"
    }

    var isStatusError: Bool {
        lastErrorText != nil
    }

    var debugText: String {
        if sharedDefaults == nil {
            return "App Group nil"
        }
        return "T:\(taskDataBytes) C:\(calendarDataBytes) WC:\(wcStatus) payload:\(hasReceivedPayload ? "y" : "n")"
    }

    private var taskDataBytes: Int {
        sharedDefaults?.data(forKey: taskSnapshotKey)?.count ?? 0
    }

    private var calendarDataBytes: Int {
        sharedDefaults?.data(forKey: calendarSnapshotKey)?.count ?? 0
    }

    private var wcStatus: String {
        guard WCSession.isSupported() else { return "na" }
        let session = WCSession.default
        return session.isReachable ? "on" : "off"
    }

    func toggle(_ task: WatchTask) {
        guard let index = tasks.firstIndex(where: { $0.id == task.id }) else { return }
        tasks[index].isCompleted.toggle()
        tasks[index].updatedAt = Date()
        if tasks[index].isCompleted {
            sessionCompletedIds.insert(task.id)
            recentCompletionTimes[task.id] = Date()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.recentCompletionTimes[task.id] = nil
            }
        } else {
            sessionCompletedIds.remove(task.id)
            recentCompletionTimes[task.id] = nil
        }

        let updated = tasks[index]
        writeUpdatedTask(updated)
    }

    func endTaskSession() {
        if !tasks.isEmpty {
            tasks.removeAll { $0.isCompleted }
        }
        sessionCompletedIds.removeAll()
        recentCompletionTimes.removeAll()
    }

    private func isRecentlyCompleted(_ task: WatchTask) -> Bool {
        guard let timestamp = recentCompletionTimes[task.id] else { return false }
        return Date().timeIntervalSince(timestamp) < 1.0
    }

    func priorityScore(for task: WatchTask, on date: Date) -> Int {
        let calendar = Calendar.current
        let startOfDay = calendar.startOfDay(for: date)

        if let dueDate = task.dueDate {
            let dueStart = calendar.startOfDay(for: dueDate)
            let dayDelta = calendar.dateComponents([.day], from: startOfDay, to: dueStart).day ?? 0
            if dayDelta < 0 {
                return 5
            }
            if dayDelta <= 1 {
                return 4
            }
            if dayDelta <= 5 {
                return 2
            }
            return 1
        }

        let ageDays = max(calendar.dateComponents([.day], from: calendar.startOfDay(for: task.createdAt), to: startOfDay).day ?? 0, 0)
        if ageDays >= 7 {
            return 5
        }
        if ageDays >= 5 {
            return 3
        }
        if ageDays >= 2 {
            return 2
        }
        return 1
    }

    private func writeUpdatedTask(_ task: WatchTask) {
        guard let defaults = sharedDefaults else { return }
        let snapshotDate = Calendar.current.startOfDay(for: task.date)
        let existingData = defaults.data(forKey: taskSnapshotKey)
        var widgetTasks: [WidgetTask] = []
        if let existingData,
           let decoded = try? decoder.decode(WidgetTaskSnapshot.self, from: existingData) {
            widgetTasks = decoded.tasks
        }

        if let index = widgetTasks.firstIndex(where: { $0.id == task.id }) {
            widgetTasks[index].isCompleted = task.isCompleted
        } else {
            widgetTasks.append(
                WidgetTask(
                    id: task.id,
                    title: task.title,
                    isCompleted: task.isCompleted,
                    priority: task.priority,
                    dueDate: task.dueDate
                )
            )
        }

        let snapshot = WidgetTaskSnapshot(date: snapshotDate, tasks: widgetTasks)
        guard let updatedData = try? encoder.encode(snapshot) else { return }
        defaults.set(updatedData, forKey: taskSnapshotKey)
        defaults.set(Date().timeIntervalSince1970, forKey: taskSnapshotUpdatedKey)
        isConnected = true
        sendTickUpdate(task)
    }
}

struct WatchTask: Identifiable, Codable {
    let id: UUID
    var title: String
    var priority: String
    var isCompleted: Bool
    var date: Date
    var createdAt: Date
    var updatedAt: Date
    var dueDate: Date?
    var isDeleted: Bool

    init(sync: WatchSyncTask) {
        self.id = sync.id
        self.title = sync.title
        self.priority = sync.priority
        self.isCompleted = sync.isCompleted
        self.date = sync.date
        self.createdAt = sync.createdAt
        self.updatedAt = sync.updatedAt
        self.dueDate = sync.dueDate
        self.isDeleted = sync.isDeleted
    }

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case priority
        case isCompleted
        case date
        case createdAt
        case updatedAt
        case dueDate
        case isDeleted
    }

    init(
        id: UUID,
        title: String,
        priority: String,
        isCompleted: Bool,
        date: Date,
        createdAt: Date,
        updatedAt: Date,
        dueDate: Date?,
        isDeleted: Bool
    ) {
        self.id = id
        self.title = title
        self.priority = priority
        self.isCompleted = isCompleted
        self.date = date
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.dueDate = dueDate
        self.isDeleted = isDeleted
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        priority = try container.decode(String.self, forKey: .priority)
        isCompleted = try container.decode(Bool.self, forKey: .isCompleted)
        date = try container.decode(Date.self, forKey: .date)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt
        dueDate = try container.decodeIfPresent(Date.self, forKey: .dueDate)
        isDeleted = try container.decodeIfPresent(Bool.self, forKey: .isDeleted) ?? false
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(title, forKey: .title)
        try container.encode(priority, forKey: .priority)
        try container.encode(isCompleted, forKey: .isCompleted)
        try container.encode(date, forKey: .date)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(updatedAt, forKey: .updatedAt)
        try container.encodeIfPresent(dueDate, forKey: .dueDate)
        try container.encode(isDeleted, forKey: .isDeleted)
    }
}

struct WatchEvent: Identifiable {
    let id: UUID
    let date: Date
    let startMinutes: Int
    let durationMinutes: Int
    let title: String
    let detail: String?
    let location: String?
    let calendarName: String?
    let color: Color
    let updatedAt: Date
    let isDeleted: Bool

    fileprivate init(widgetEvent: WidgetEvent) {
        self.id = widgetEvent.id
        self.date = Calendar.current.startOfDay(for: widgetEvent.startDate)
        self.startMinutes = Calendar.current.dateComponents([.minute], from: date, to: widgetEvent.startDate).minute ?? 0
        let duration = max(Int(widgetEvent.endDate.timeIntervalSince(widgetEvent.startDate) / 60), 0)
        self.durationMinutes = duration
        self.title = widgetEvent.title
        self.detail = nil
        self.location = widgetEvent.location
        self.calendarName = widgetEvent.calendarName
        self.color = WatchEvent.colorFromComponents(widgetEvent.colorComponents)
        self.updatedAt = widgetEvent.startDate
        self.isDeleted = false
    }

    var isCurrent: Bool {
        let now = Date()
        return startDate <= now && endDate > now
    }

    var startDate: Date {
        let calendar = Calendar.current
        var components = calendar.dateComponents([.year, .month, .day], from: date)
        components.hour = startMinutes / 60
        components.minute = startMinutes % 60
        return calendar.date(from: components) ?? date
    }

    var endDate: Date {
        Calendar.current.date(byAdding: .minute, value: durationMinutes, to: startDate) ?? startDate
    }

    var timeRangeLabel: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return "\(formatter.string(from: startDate)) - \(formatter.string(from: endDate))"
    }

    var isToday: Bool {
        Calendar.current.isDateInToday(date)
    }

    var dayLabel: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE d MMM"
        return formatter.string(from: date)
    }

    private static func colorFromComponents(_ components: [Double]) -> Color {
        let r = components.count > 0 ? components[0] : 0
        let g = components.count > 1 ? components[1] : 0
        let b = components.count > 2 ? components[2] : 0
        let a = components.count > 3 ? components[3] : 1
        return Color(.sRGB, red: r, green: g, blue: b, opacity: a)
    }
}

private struct WidgetTaskSnapshot: Codable {
    let date: Date
    var tasks: [WidgetTask]
}

private struct WidgetTask: Codable, Identifiable {
    let id: UUID
    let title: String
    var isCompleted: Bool
    let priority: String
    let dueDate: Date?
}

private struct WidgetCalendarSnapshot: Codable {
    let date: Date
    let events: [WidgetEvent]
}

private struct WidgetEvent: Codable, Identifiable {
    let id: UUID
    let title: String
    let startDate: Date
    let endDate: Date
    let colorComponents: [Double]
    let location: String?
    let calendarName: String?

    init(from syncEvent: WatchSyncEvent) {
        self.id = syncEvent.id
        self.title = syncEvent.title
        self.startDate = syncEvent.startDate
        self.endDate = syncEvent.endDate
        self.colorComponents = syncEvent.colorComponents
        self.location = syncEvent.location
        self.calendarName = syncEvent.calendarName
    }
}

#Preview {
    ContentView()
}
