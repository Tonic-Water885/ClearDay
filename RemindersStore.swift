import SwiftUI
import EventKit
import Combine
import CryptoKit

struct ReminderOption: Identifiable, Equatable {
    let id: String
    let title: String
    let color: Color
}

struct ReminderTask: Identifiable, Equatable {
    let id: String
    let title: String
    let isCompleted: Bool
    let priority: Task.Priority
    let dueDate: Date?
    let listID: String
    let listName: String
}

@MainActor
final class RemindersStore: ObservableObject {
    private let eventStore = EKEventStore()
    private var accessGranted = false
    private var changeObserver: AnyCancellable?
    private var isUpdatingSelection = false
    private var integrationEnabled = true

    @Published private(set) var reminderOptions: [ReminderOption] = []
    @Published var selectedReminderListIDs: Set<String> = [] {
        didSet {
            guard !isUpdatingSelection else { return }
            persistSelectedLists()
            refreshReminders()
        }
    }
    @Published private(set) var tasksByDay: [Date: [Task]] = [:]

    private let selectedListsKey = "RemindersStore.selectedLists.v1"

    init() {
        loadSelectedLists()
        changeObserver = NotificationCenter.default.publisher(for: .EKEventStoreChanged)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.refreshReminders()
            }
    }

    func requestAccessIfNeeded() async {
        guard !accessGranted else { return }
        do {
            if #available(iOS 17.0, *) {
                accessGranted = try await eventStore.requestFullAccessToReminders()
            } else {
                accessGranted = try await eventStore.requestAccess(to: .reminder)
            }
        } catch {
            accessGranted = false
        }

        if accessGranted {
            refreshReminders()
        }
    }

    func reminders(for date: Date) -> [Task] {
        let day = Calendar.current.startOfDay(for: date)
        return tasksByDay[day] ?? []
    }

    func setSelectedList(_ id: String, isOn: Bool) {
        if isOn {
            selectedReminderListIDs.insert(id)
        } else {
            selectedReminderListIDs.remove(id)
        }
    }

    func setIntegrationEnabled(_ enabled: Bool) {
        integrationEnabled = enabled
        if enabled {
            refreshReminders()
        } else {
            tasksByDay = [:]
        }
    }

    func toggleCompletion(for task: Task) {
        guard let reminderID = task.reminderID else { return }
        updateLocalCompletion(reminderID: reminderID)
        guard let reminder = eventStore.calendarItem(withIdentifier: reminderID) as? EKReminder else { return }
        reminder.isCompleted.toggle()
        do {
            try eventStore.save(reminder, commit: true)
            refreshReminders()
        } catch {
            return
        }
    }

    private func refreshReminders() {
        guard accessGranted else {
            if !integrationEnabled {
                tasksByDay = [:]
            }
            return
        }
        refreshReminderOptions()
        guard integrationEnabled else {
            tasksByDay = [:]
            return
        }
        if selectedReminderListIDs.isEmpty {
            tasksByDay = [:]
            return
        }
        let calendars = selectedListsForFetch()
        let predicate = eventStore.predicateForReminders(in: calendars)
        eventStore.fetchReminders(matching: predicate) { [weak self] reminders in
            guard let self else { return }
            let mapped = (reminders ?? [])
                .filter { !$0.isCompleted }
                .map { reminder in
                    self.mapReminder(reminder)
                }
            let deduped = Dictionary(grouping: mapped, by: { $0.reminderID ?? $0.id.uuidString })
                .compactMap { $0.value.first }
            let calendar = Calendar.current
            let grouped = Dictionary(grouping: deduped) { task in
                calendar.startOfDay(for: task.dueDate ?? Date())
            }
            DispatchQueue.main.async {
                self.tasksByDay = grouped
            }
        }
    }

    private func refreshReminderOptions() {
        let calendars = eventStore.calendars(for: .reminder)
        reminderOptions = calendars.map {
            ReminderOption(id: $0.calendarIdentifier, title: $0.title, color: Color($0.cgColor))
        }.sorted { $0.title < $1.title }
        isUpdatingSelection = true
        let available = Set(reminderOptions.map(\.id))
        if selectedReminderListIDs.isEmpty, integrationEnabled {
            selectedReminderListIDs = available
            persistSelectedLists()
        } else {
            selectedReminderListIDs = selectedReminderListIDs.intersection(available)
        }
        isUpdatingSelection = false
    }

    private func selectedListsForFetch() -> [EKCalendar]? {
        let calendars = eventStore.calendars(for: .reminder)
        if selectedReminderListIDs.isEmpty {
            return []
        }
        return calendars.filter { selectedReminderListIDs.contains($0.calendarIdentifier) }
    }

    private func mapReminder(_ reminder: EKReminder) -> Task {
        let dueDate = dueDateFromComponents(reminder.dueDateComponents)
        let priority = priorityFromReminder(reminder.priority)
        let hasTime = reminder.dueDateComponents?.hour != nil || reminder.dueDateComponents?.minute != nil
        return Task(
            id: stableUUID(from: reminder.calendarItemIdentifier),
            title: reminder.title,
            priority: priority,
            isCompleted: reminder.isCompleted,
            date: Calendar.current.startOfDay(for: dueDate ?? Date()),
            isCarriedOver: false,
            createdAt: reminder.creationDate ?? Date(),
            dueDate: dueDate,
            dueTimeEnabled: dueDate != nil && hasTime,
            reminderID: reminder.calendarItemIdentifier,
            reminderListName: reminder.calendar.title
        )
    }

    private func updateLocalCompletion(reminderID: String) {
        var updated: [Date: [Task]] = tasksByDay
        for (day, tasks) in tasksByDay {
            if let index = tasks.firstIndex(where: { $0.reminderID == reminderID }) {
                var dayTasks = tasks
                dayTasks[index].isCompleted.toggle()
                updated[day] = dayTasks
            }
        }
        tasksByDay = updated
    }

    private func stableUUID(from string: String) -> UUID {
        let digest = SHA256.hash(data: Data(string.utf8))
        var bytes = Array(digest.prefix(16))
        if bytes.count < 16 {
            bytes += [UInt8](repeating: 0, count: 16 - bytes.count)
        }
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3],
            bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11],
            bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }

    private func dueDateFromComponents(_ components: DateComponents?) -> Date? {
        guard var components else { return nil }
        if components.calendar == nil { components.calendar = Calendar.current }
        if components.timeZone == nil { components.timeZone = TimeZone.current }
        return components.date
    }

    private func priorityFromReminder(_ value: Int) -> Task.Priority {
        switch value {
        case 1...4:
            return .high
        case 5:
            return .important
        case 6...8:
            return .nice
        default:
            return .important
        }
    }

    private func persistSelectedLists() {
        let ids = Array(selectedReminderListIDs)
        UserDefaults.standard.set(ids, forKey: selectedListsKey)
    }

    private func loadSelectedLists() {
        if let ids = UserDefaults.standard.array(forKey: selectedListsKey) as? [String] {
            selectedReminderListIDs = Set(ids)
        }
    }

    func resetAppState() {
        isUpdatingSelection = true
        selectedReminderListIDs = []
        isUpdatingSelection = false
        tasksByDay = [:]
        UserDefaults.standard.removeObject(forKey: selectedListsKey)
    }
}
