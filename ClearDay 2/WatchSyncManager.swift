import Foundation
import WatchConnectivity
import Combine

@MainActor
final class WatchSyncManager: NSObject, ObservableObject, WCSessionDelegate {
    private weak var taskStore: TaskStore?
    private weak var calendarStore: CalendarEventStore?
    private weak var localEventStore: LocalEventStore?
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private var pendingTickUpdates: [WatchSyncTask] = []

    override init() {
        super.init()
        encoder.dateEncodingStrategy = .iso8601
        decoder.dateDecodingStrategy = .iso8601
        activateSessionIfNeeded()
    }

    func configure(taskStore: TaskStore, calendarStore: CalendarEventStore, localEventStore: LocalEventStore) {
        self.taskStore = taskStore
        self.calendarStore = calendarStore
        self.localEventStore = localEventStore
        applyPendingTickUpdatesIfNeeded()
        activateSessionIfNeeded()
    }

    func sendSnapshotNow() {
        guard WCSession.isSupported() else { return }
        let payload = buildPayload()
        guard let data = try? encoder.encode(payload) else { return }
        let context: [String: Any] = ["watchSyncPayload": data]
        try? WCSession.default.updateApplicationContext(context)
    }

    private func activateSessionIfNeeded() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        if session.delegate == nil {
            session.delegate = self
        }
        if session.activationState != .activated {
            session.activate()
        }
    }

    private func buildPayload() -> WatchSyncPayload {
        let isPremiumUnlocked = UserDefaults.standard.bool(forKey: PremiumManager.entitlementDefaultsKey)
        guard isPremiumUnlocked else {
            return WatchSyncPayload(
                isPremiumUnlocked: false,
                taskSnapshot: nil,
                calendarSnapshot: nil
            )
        }

        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let days = (0...2).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }

        var tasks: [WatchSyncTask] = []
        if let taskStore {
            let allTasks = taskStore.localTasksForSync().filter { $0.reminderID == nil }
            let allowedDays = Set(days.map { calendar.startOfDay(for: $0) })
            tasks = allTasks.filter { allowedDays.contains(calendar.startOfDay(for: $0.date)) }
                .map { task in
                    WatchSyncTask(
                        id: task.id,
                        title: task.title,
                        priority: task.priority.rawValue,
                        isCompleted: task.isCompleted,
                        date: calendar.startOfDay(for: task.date),
                        createdAt: task.createdAt,
                        updatedAt: task.updatedAt,
                        dueDate: task.dueDate,
                        isDeleted: task.isDeleted
                    )
                }
        }
        let taskSnapshot = WatchSyncTaskSnapshot(date: today, tasks: tasks)

        var events: [WatchSyncEvent] = []
        if let calendarStore, let localEventStore {
            events = days.flatMap { day in
                let combined = calendarStore.events(for: day) + localEventStore.events(for: day)
                return combined.map { event in
                    WatchSyncEvent(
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
        }
        let calendarSnapshot = WatchSyncCalendarSnapshot(date: today, events: events)

        return WatchSyncPayload(
            isPremiumUnlocked: true,
            taskSnapshot: taskSnapshot,
            calendarSnapshot: calendarSnapshot
        )
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        if activationState == .activated {
            sendSnapshotNow()
        }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    func session(_ session: WCSession, didReceiveMessage message: [String : Any], replyHandler: @escaping ([String : Any]) -> Void) {
        if message["requestSync"] as? Bool == true {
            let payload = buildPayload()
            if let data = try? encoder.encode(payload) {
                replyHandler(["watchSyncPayload": data])
            } else {
                replyHandler([:])
            }
            return
        }

        if let tickData = message["tickTask"] as? Data,
           let syncTask = try? decoder.decode(WatchSyncTask.self, from: tickData) {
            DispatchQueue.main.async { [weak self] in
                self?.applyTickUpdate(syncTask)
            }
        }
        replyHandler([:])
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String : Any] = [:]) {
        if let tickData = userInfo["tickTask"] as? Data,
           let syncTask = try? decoder.decode(WatchSyncTask.self, from: tickData) {
            DispatchQueue.main.async { [weak self] in
                self?.applyTickUpdate(syncTask)
            }
        }
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String : Any]) {
        if let tickData = applicationContext["tickTask"] as? Data,
           let syncTask = try? decoder.decode(WatchSyncTask.self, from: tickData) {
            DispatchQueue.main.async { [weak self] in
                self?.applyTickUpdate(syncTask)
            }
        }
    }

    private func applyTickUpdate(_ syncTask: WatchSyncTask) {
        guard let taskStore else {
            pendingTickUpdates.append(syncTask)
            return
        }
        taskStore.toggleTaskById(syncTask.id, isCompleted: syncTask.isCompleted, updatedAt: syncTask.updatedAt)
        sendSnapshotNow()
    }

    private func applyPendingTickUpdatesIfNeeded() {
        guard !pendingTickUpdates.isEmpty, let taskStore else { return }
        let updates = pendingTickUpdates
        pendingTickUpdates.removeAll()
        for update in updates {
            taskStore.toggleTaskById(update.id, isCompleted: update.isCompleted, updatedAt: update.updatedAt)
        }
        sendSnapshotNow()
    }
}
