import Foundation
import SwiftUI
import Combine

struct TaskDayNote: Codable, Equatable {
    let date: Date
    var text: String
    var updatedAt: Date
    var isDeleted: Bool
}

@MainActor
final class TaskStore: ObservableObject {
    private let storageKey = "TaskStore.tasksByDay.v1"
    private let notesStorageKey = "TaskStore.notesByDay.v1"
    private let suggestionDismissKey = "TaskStore.suggestionDismissed.v1"
    private let widgetSyncKey = "TaskStore.widgetSync.v1"
    private let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar.current
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    @Published private var tasksByDay: [Date: [Task]] = [:] {
        didSet {
            persistTasks()
        }
    }

    @Published private var reminderTasksByDay: [Date: [Task]] = [:]
    @Published private var notesByDay: [Date: TaskDayNote] = [:] {
        didSet {
            persistNotes()
        }
    }
    @Published private var recentCompletionTimes: [UUID: Date] = [:]

    private var dismissedSuggestions: [UUID: TimeInterval] = [:] {
        didSet {
            persistDismissedSuggestions()
        }
    }

    init() {
        loadTasks()
        loadNotes()
        loadDismissedSuggestions()
        syncFromWidgetIfNeeded()
    }

    struct SuggestionEntry: Identifiable {
        let id = UUID()
        let task: Task
        let message: String
    }

    func tasks(for date: Date, priority: Task.Priority) -> [Task] {
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: date)
        let tasks = combinedTasks(for: day)
        let filtered = tasks.filter { $0.priority == priority }
        return filtered.sorted { lhs, rhs in
            let leftCompleted = lhs.isCompleted && !isRecentlyCompleted(lhs)
            let rightCompleted = rhs.isCompleted && !isRecentlyCompleted(rhs)
            if leftCompleted != rightCompleted {
                return !leftCompleted
            }
            let leftScore = priorityScore(for: lhs, on: day)
            let rightScore = priorityScore(for: rhs, on: day)
            if leftScore != rightScore {
                return leftScore > rightScore
            }
            let leftDue = lhs.dueDate.map { calendar.startOfDay(for: $0) }
            let rightDue = rhs.dueDate.map { calendar.startOfDay(for: $0) }
            if leftDue != rightDue {
                switch (leftDue, rightDue) {
                case let (.some(left), .some(right)):
                    return left < right
                case (.some, nil):
                    return true
                case (nil, .some):
                    return false
                case (nil, nil):
                    break
                }
            }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
    }

    func addTask(
        _ text: String,
        priority: Task.Priority,
        date: Date,
        dueDate: Date? = nil,
        dueTimeEnabled: Bool = false,
        repeatRule: Task.RepeatRule? = nil
    ) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let day = Calendar.current.startOfDay(for: date)
        var tasks = tasksByDay[day] ?? []
        let now = Date()
        let recurrenceID = repeatRule == nil ? nil : UUID()
        let lineageID = UUID()
        tasks.append(
            Task(
                title: trimmed,
                priority: priority,
                date: day,
                createdAt: now,
                dueDate: dueDate,
                dueTimeEnabled: dueDate == nil ? false : dueTimeEnabled,
                repeatRule: repeatRule,
                repeatAnchorDate: repeatRule == nil ? nil : day,
                recurrenceID: recurrenceID,
                lineageID: lineageID,
                updatedAt: now
            )
        )
        tasksByDay[day] = tasks
    }

    func noteText(for date: Date) -> String {
        let day = Calendar.current.startOfDay(for: date)
        guard let note = notesByDay[day], !note.isDeleted else { return "" }
        return note.text
    }

    func updateNoteText(_ text: String, on date: Date) {
        let day = Calendar.current.startOfDay(for: date)
        let now = Date()
        let isEmpty = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        if var existing = notesByDay[day] {
            existing.text = isEmpty ? "" : text
            existing.updatedAt = now
            existing.isDeleted = isEmpty
            notesByDay[day] = existing
        } else if !isEmpty {
            notesByDay[day] = TaskDayNote(date: day, text: text, updatedAt: now, isDeleted: false)
        }
    }

    func localNotesForSync() -> [TaskDayNote] {
        Array(notesByDay.values)
    }

    func reconcileSyncedNotes(_ notes: [TaskDayNote]) {
        guard !notes.isEmpty else { return }
        var updated = notesByDay

        for remote in notes {
            let day = Calendar.current.startOfDay(for: remote.date)
            if let local = updated[day], local.updatedAt > remote.updatedAt {
                continue
            }
            updated[day] = remote
        }

        notesByDay = updated
    }

    func toggle(_ task: Task, on date: Date) {
        guard task.reminderID == nil else { return }
        let day = Calendar.current.startOfDay(for: date)
        let newCompletionState = !task.isCompleted
        guard let updatedTask = updateTaskLineage(for: task.id, on: day, fallbackTask: task, updatedAt: Date(), mutate: {
            $0.isCompleted = newCompletionState
        }) else { return }
        if updatedTask.isCompleted {
            recentCompletionTimes[task.id] = Date()
            createNextRecurringTask(from: updatedTask)
            carryOverIfNeeded(to: day)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.recentCompletionTimes[task.id] = nil
            }
        } else {
            recentCompletionTimes[task.id] = nil
        }
    }

    func toggleTaskById(_ id: UUID, isCompleted: Bool, updatedAt: Date) {
        for (day, tasks) in tasksByDay {
            guard let index = tasks.firstIndex(where: { $0.id == id }) else { continue }
            guard tasks[index].reminderID == nil else { continue }
            if tasks[index].updatedAt > updatedAt { return }
            let existing = tasks[index]
            let wasCompleted = existing.isCompleted
            guard let updatedTask = updateTaskLineage(for: id, on: day, fallbackTask: existing, updatedAt: max(updatedAt, Date()), mutate: {
                $0.isCompleted = isCompleted
            }) else { return }
            if isCompleted && !wasCompleted {
                recentCompletionTimes[id] = Date()
                createNextRecurringTask(from: updatedTask)
                carryOverIfNeeded(to: day)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                    self?.recentCompletionTimes[id] = nil
                }
            } else if !isCompleted {
                recentCompletionTimes[id] = nil
            }
            return
        }
    }

    func updateTitle(for taskID: UUID, on date: Date, title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let day = Calendar.current.startOfDay(for: date)
        _ = replaceTaskLineage(for: taskID, on: day, updatedAt: Date()) { existing in
            Task(
                id: existing.id,
                title: trimmed,
                priority: existing.priority,
                isCompleted: existing.isCompleted,
                date: existing.date,
                isCarriedOver: existing.isCarriedOver,
                createdAt: existing.createdAt,
                dueDate: existing.dueDate,
                dueTimeEnabled: existing.dueTimeEnabled,
                repeatRule: existing.repeatRule,
                repeatAnchorDate: existing.repeatAnchorDate,
                recurrenceID: existing.recurrenceID,
                lineageID: existing.lineageID,
                reminderID: existing.reminderID,
                reminderListName: existing.reminderListName,
                updatedAt: existing.updatedAt,
                isDeleted: existing.isDeleted
            )
        }
    }

    func updateDueDate(for taskID: UUID, on date: Date, dueDate: Date?, dueTimeEnabled: Bool) {
        let day = Calendar.current.startOfDay(for: date)
        _ = updateTaskLineage(for: taskID, on: day, updatedAt: Date()) {
            $0.dueDate = dueDate
            $0.dueTimeEnabled = dueDate == nil ? false : dueTimeEnabled
        }
    }

    func dueTasks(for date: Date) -> [Task] {
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: date)
        let allTasks = tasksByDay.values.flatMap { $0 } + reminderTasksByDay.values.flatMap { $0 }
        var latestByKey: [String: Task] = [:]

        for task in allTasks {
            guard !task.isDeleted, !task.isCompleted, let dueDate = task.dueDate else { continue }
            guard calendar.isDate(calendar.startOfDay(for: dueDate), inSameDayAs: day) else { continue }
            let key = task.lineageID?.uuidString ?? task.reminderID ?? task.id.uuidString
            if let existing = latestByKey[key], existing.updatedAt > task.updatedAt {
                continue
            }
            latestByKey[key] = task
        }

        return latestByKey.values.sorted { lhs, rhs in
            let lhsDate = lhs.dueDate ?? day
            let rhsDate = rhs.dueDate ?? day
            if lhsDate != rhsDate {
                return lhsDate < rhsDate
            }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
    }

    func updateRepeatRule(for taskID: UUID, on date: Date, repeatRule: Task.RepeatRule?) {
        let day = Calendar.current.startOfDay(for: date)
        _ = updateTaskLineage(for: taskID, on: day, updatedAt: Date()) {
            $0.repeatRule = repeatRule
            $0.repeatAnchorDate = repeatRule == nil ? nil : Calendar.current.startOfDay(for: $0.repeatAnchorDate ?? $0.date)
            $0.recurrenceID = repeatRule == nil ? nil : ($0.recurrenceID ?? $0.id)
        }
    }

    func delete(_ task: Task, on date: Date) {
        guard task.reminderID == nil else { return }
        let day = Calendar.current.startOfDay(for: date)
        _ = updateTaskLineage(for: task.id, on: day, fallbackTask: task, updatedAt: Date()) {
            $0.isDeleted = true
        }
    }

    func move(_ taskID: UUID, on date: Date, to priority: Task.Priority) {
        let day = Calendar.current.startOfDay(for: date)
        _ = replaceTaskLineage(for: taskID, on: day, updatedAt: Date()) { existing in
            Task(
                id: existing.id,
                title: existing.title,
                priority: priority,
                isCompleted: existing.isCompleted,
                date: existing.date,
                isCarriedOver: existing.isCarriedOver,
                createdAt: existing.createdAt,
                dueDate: existing.dueDate,
                dueTimeEnabled: existing.dueTimeEnabled,
                repeatRule: existing.repeatRule,
                repeatAnchorDate: existing.repeatAnchorDate,
                recurrenceID: existing.recurrenceID,
                lineageID: existing.lineageID,
                reminderID: existing.reminderID,
                reminderListName: existing.reminderListName,
                updatedAt: existing.updatedAt,
                isDeleted: existing.isDeleted
            )
        }
    }

    func toggleFirstTask(matching title: String, on date: Date) {
        let day = Calendar.current.startOfDay(for: date)
        guard var tasks = tasksByDay[day] else { return }
        guard let index = tasks.firstIndex(where: { $0.title == title }) else { return }
        tasks[index].isCompleted.toggle()
        tasks[index].updatedAt = Date()
        if tasks[index].isCompleted {
            recentCompletionTimes[tasks[index].id] = Date()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.recentCompletionTimes[tasks[index].id] = nil
            }
        } else {
            recentCompletionTimes[tasks[index].id] = nil
        }
        tasksByDay[day] = tasks
    }

    private func isRecentlyCompleted(_ task: Task) -> Bool {
        guard let timestamp = recentCompletionTimes[task.id] else { return false }
        return Date().timeIntervalSince(timestamp) < 1.0
    }

    private func priorityScore(for task: Task, on date: Date) -> Int {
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

    func carryOverIfNeeded(to date: Date) {
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: date)
        ensureRecurringTasksExist(for: day)
        let maxLookbackDays = 60
        var latestOpenTaskByLineage: [UUID: Task] = [:]
        for offset in 1...maxLookbackDays {
            guard let candidate = calendar.date(byAdding: .day, value: -offset, to: day) else { continue }
            guard let tasks = tasksByDay[candidate] else { continue }
            for task in tasks where task.reminderID == nil && !task.isCompleted && !task.isDeleted {
                let lineageID = task.lineageID ?? task.id
                if let existing = latestOpenTaskByLineage[lineageID] {
                    if task.date > existing.date || (task.date == existing.date && task.updatedAt > existing.updatedAt) {
                        latestOpenTaskByLineage[lineageID] = task
                    }
                } else {
                    latestOpenTaskByLineage[lineageID] = task
                }
            }
        }

        guard !latestOpenTaskByLineage.isEmpty else { return }
        let existingTodayTasks = tasksByDay[day] ?? []
        let existingTodayLineages = Set(existingTodayTasks.compactMap(\.lineageID))
        let now = Date()
        let carryOver = latestOpenTaskByLineage
            .values
            .filter { !existingTodayLineages.contains($0.lineageID ?? $0.id) }
            .sorted { lhs, rhs in
                if lhs.createdAt != rhs.createdAt {
                    return lhs.createdAt < rhs.createdAt
                }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
            .map {
                Task(
                    id: UUID(),
                    title: $0.title,
                    priority: $0.priority,
                    isCompleted: false,
                    date: day,
                    isCarriedOver: true,
                    createdAt: $0.createdAt,
                    dueDate: $0.dueDate,
                    dueTimeEnabled: $0.dueTimeEnabled,
                    repeatRule: $0.repeatRule,
                    repeatAnchorDate: $0.repeatAnchorDate,
                    recurrenceID: $0.recurrenceID,
                    lineageID: $0.lineageID ?? $0.id,
                    updatedAt: now,
                    isDeleted: $0.isDeleted
                )
            }

        if !carryOver.isEmpty {
            tasksByDay[day] = existingTodayTasks + carryOver
        }
    }

    func remainingCount(for date: Date) -> Int {
        let day = Calendar.current.startOfDay(for: date)
        let tasks = combinedTasks(for: day)
        return tasks.filter { !$0.isCompleted }.count
    }

    func suggestionEntries(for date: Date) -> [SuggestionEntry] {
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: date)
        let tasks = (tasksByDay[day] ?? []).filter { !$0.isDeleted }
        let weekSeconds: TimeInterval = 7 * 24 * 60 * 60

        let entries = tasks.compactMap { task -> SuggestionEntry? in
            guard !task.isCompleted else { return nil }

            let overdue: Bool
            if let dueDate = task.dueDate {
                let dueStart = calendar.startOfDay(for: dueDate)
                overdue = dueStart < day
            } else {
                overdue = false
            }

            let priority = priorityScore(for: task, on: day)
            guard priority == 5 else { return nil }

            if let dismissedAt = dismissedSuggestions[task.id],
               day.timeIntervalSince1970 - dismissedAt < weekSeconds {
                return nil
            }

            let message = overdue
                ? "This task is overdue. Would you like to do it now?"
                : "This task has been pending for over a week. Want to complete it now?"
            return SuggestionEntry(task: task, message: message)
        }

        return entries.sorted { lhs, rhs in
            let lhsOverdue = lhs.message.contains("overdue")
            let rhsOverdue = rhs.message.contains("overdue")
            if lhsOverdue != rhsOverdue {
                return lhsOverdue
            }
            return lhs.task.createdAt < rhs.task.createdAt
        }
    }

    func localTasksForSync() -> [Task] {
        tasksByDay.values.flatMap { $0 }.filter { $0.reminderID == nil }
    }

    func mergeSyncedTasks(_ tasks: [Task]) {
        guard !tasks.isEmpty else { return }
        let calendar = Calendar.current
        var updated = tasksByDay

        var existingById: [UUID: Task] = [:]
        for dayTasks in updated.values {
            for task in dayTasks {
                if let existing = existingById[task.id] {
                    if task.updatedAt > existing.updatedAt {
                        existingById[task.id] = task
                    }
                } else {
                    existingById[task.id] = task
                }
            }
        }

        for task in tasks {
            if let existing = existingById[task.id], existing.updatedAt > task.updatedAt {
                continue
            }

            for (dayKey, dayTasks) in updated {
                if dayTasks.contains(where: { $0.id == task.id }) {
                    updated[dayKey] = dayTasks.filter { $0.id != task.id }
                }
            }

            let day = calendar.startOfDay(for: task.date)
            var dayTasks = updated[day] ?? []
            dayTasks.append(task)
            updated[day] = dayTasks
        }

        tasksByDay = updated
    }

    func replaceSyncedTasks(_ tasks: [Task]) {
        let calendar = Calendar.current
        var updated: [Date: [Task]] = [:]
        for task in tasks where !task.isDeleted {
            let day = calendar.startOfDay(for: task.date)
            var dayTasks = updated[day] ?? []
            dayTasks.append(task)
            updated[day] = dayTasks
        }
        tasksByDay = updated
    }

    func reconcileSyncedTasks(_ tasks: [Task]) {
        guard !tasks.isEmpty else { return }
        let calendar = Calendar.current
        var updated = tasksByDay

        func removeTask(id: UUID) {
            for (dayKey, dayTasks) in updated {
                if dayTasks.contains(where: { $0.id == id }) {
                    updated[dayKey] = dayTasks.filter { $0.id != id }
                }
            }
        }

        for remote in tasks {
            var local: Task? = nil
            for dayTasks in updated.values {
                if let match = dayTasks.first(where: { $0.id == remote.id }) {
                    local = match
                    break
                }
            }

            if remote.isDeleted {
                if let local, local.updatedAt > remote.updatedAt {
                    continue
                }
                removeTask(id: remote.id)
                continue
            }

            if let local {
                guard remote.updatedAt > local.updatedAt else { continue }
                removeTask(id: remote.id)
            }

            let day = calendar.startOfDay(for: remote.date)
            var dayTasks = updated[day] ?? []
            dayTasks.append(remote)
            updated[day] = dayTasks
        }

        tasksByDay = updated
    }

    func dismissSuggestion(_ taskID: UUID, on date: Date) {
        let day = Calendar.current.startOfDay(for: date)
        objectWillChange.send()
        dismissedSuggestions[taskID] = day.timeIntervalSince1970
    }

    private func persistTasks() {
        let keyedTasks = tasksByDay.reduce(into: [String: [Task]]()) { result, entry in
            let key = dayFormatter.string(from: entry.key)
            result[key] = entry.value
        }

        do {
            let data = try JSONEncoder().encode(keyedTasks)
            UserDefaults.standard.set(data, forKey: storageKey)
        } catch {
            assertionFailure("Failed to persist tasks: \(error)")
        }

        writeWidgetSnapshot(for: Date())
    }

    private func persistNotes() {
        let keyedNotes = notesByDay.reduce(into: [String: TaskDayNote]()) { result, entry in
            let key = dayFormatter.string(from: entry.key)
            result[key] = entry.value
        }

        do {
            let data = try JSONEncoder().encode(keyedNotes)
            UserDefaults.standard.set(data, forKey: notesStorageKey)
        } catch {
            assertionFailure("Failed to persist notes: \(error)")
        }
    }

    private func loadTasks() {
        guard let data = UserDefaults.standard.data(forKey: storageKey) else { return }
        do {
            let keyedTasks = try JSONDecoder().decode([String: [Task]].self, from: data)
            var restored: [Date: [Task]] = [:]
            for (key, tasks) in keyedTasks {
                if let day = dayFormatter.date(from: key) {
                    restored[Calendar.current.startOfDay(for: day)] = tasks
                }
            }
            tasksByDay = normalizeTaskMetadata(in: repairDuplicateTaskIDs(in: restored))
        } catch {
            assertionFailure("Failed to load tasks: \(error)")
        }
    }

    private func loadNotes() {
        guard let data = UserDefaults.standard.data(forKey: notesStorageKey) else { return }
        do {
            let keyedNotes = try JSONDecoder().decode([String: TaskDayNote].self, from: data)
            var restored: [Date: TaskDayNote] = [:]
            for (key, note) in keyedNotes {
                if let day = dayFormatter.date(from: key) {
                    restored[Calendar.current.startOfDay(for: day)] = note
                }
            }
            notesByDay = restored
        } catch {
            assertionFailure("Failed to load notes: \(error)")
        }
    }

    private func normalizeTaskMetadata(in source: [Date: [Task]]) -> [Date: [Task]] {
        let calendar = Calendar.current
        var updated = source
        var lineageByLegacyKey: [String: UUID] = [:]
        var didChange = false

        for tasks in source.values {
            for task in tasks where task.reminderID == nil {
                if let lineageID = task.lineageID {
                    lineageByLegacyKey[legacyLineageKey(for: task)] = lineageID
                }
            }
        }

        for (day, tasks) in source {
            let normalizedDay = calendar.startOfDay(for: day)
            var dayTasks = tasks
            for index in dayTasks.indices where dayTasks[index].reminderID == nil {
                let legacyKey = legacyLineageKey(for: dayTasks[index])
                let lineageID = dayTasks[index].lineageID ?? lineageByLegacyKey[legacyKey] ?? UUID()
                lineageByLegacyKey[legacyKey] = lineageID
                if dayTasks[index].lineageID != lineageID {
                    dayTasks[index].lineageID = lineageID
                    didChange = true
                }
            }
            updated[normalizedDay] = dayTasks
        }

        return didChange ? updated : source
    }

    private func repairDuplicateTaskIDs(in source: [Date: [Task]]) -> [Date: [Task]] {
        let calendar = Calendar.current
        let now = Date()
        var updated = source
        var tasksByID: [UUID: [(Date, Task)]] = [:]

        for (day, tasks) in source {
            for task in tasks where task.reminderID == nil {
                tasksByID[task.id, default: []].append((day, task))
            }
        }

        var didChange = false

        for occurrences in tasksByID.values where occurrences.count > 1 {
            let sorted = occurrences.sorted { lhs, rhs in
                if lhs.1.updatedAt != rhs.1.updatedAt {
                    return lhs.1.updatedAt > rhs.1.updatedAt
                }
                if lhs.1.date != rhs.1.date {
                    return lhs.1.date > rhs.1.date
                }
                return lhs.1.createdAt > rhs.1.createdAt
            }

            for duplicate in sorted.dropFirst() {
                let day = calendar.startOfDay(for: duplicate.0)
                guard var dayTasks = updated[day],
                      let index = dayTasks.firstIndex(where: { $0.id == duplicate.1.id }) else { continue }

                let existing = dayTasks[index]
                dayTasks[index] = Task(
                    id: UUID(),
                    title: existing.title,
                    priority: existing.priority,
                    isCompleted: existing.isCompleted,
                    date: existing.date,
                    isCarriedOver: existing.isCarriedOver,
                    createdAt: existing.createdAt,
                    dueDate: existing.dueDate,
                    dueTimeEnabled: existing.dueTimeEnabled,
                    repeatRule: existing.repeatRule,
                    repeatAnchorDate: existing.repeatAnchorDate,
                    recurrenceID: existing.recurrenceID,
                    lineageID: existing.lineageID,
                    reminderID: existing.reminderID,
                    reminderListName: existing.reminderListName,
                    updatedAt: now,
                    isDeleted: existing.isDeleted
                )
                updated[day] = dayTasks
                didChange = true
            }
        }

        return didChange ? updated : source
    }

    private func persistDismissedSuggestions() {
        let keyed = dismissedSuggestions.reduce(into: [String: Double]()) { result, entry in
            result[entry.key.uuidString] = entry.value
        }
        UserDefaults.standard.set(keyed, forKey: suggestionDismissKey)
    }

    private func loadDismissedSuggestions() {
        guard let keyed = UserDefaults.standard.dictionary(forKey: suggestionDismissKey) as? [String: Double] else { return }
        var restored: [UUID: TimeInterval] = [:]
        for (key, value) in keyed {
            if let id = UUID(uuidString: key) {
                restored[id] = value
            }
        }
        dismissedSuggestions = restored
    }

    func syncFromWidgetIfNeeded() {
        guard let snapshot = WidgetSharedStore.readTaskSnapshot() else { return }
        let lastSync = UserDefaults.standard.double(forKey: widgetSyncKey)
        guard let snapshotUpdatedAt = WidgetSharedStore.taskSnapshotUpdatedAt() else { return }
        let updatedAt = snapshotUpdatedAt.timeIntervalSince1970
        guard updatedAt > lastSync else { return }

        if snapshot.tasks.isEmpty {
            UserDefaults.standard.set(updatedAt, forKey: widgetSyncKey)
            return
        }

        let snapshotTasksByID = Dictionary(uniqueKeysWithValues: snapshot.tasks.map { ($0.id, $0) })
        var appliedChange = false

        for task in tasksByDay.values.flatMap({ $0 }) {
            guard let widgetTask = snapshotTasksByID[task.id] else { continue }
            guard task.reminderID == nil else { continue }
            guard task.isCompleted != widgetTask.isCompleted else { continue }
            toggleTaskById(task.id, isCompleted: widgetTask.isCompleted, updatedAt: snapshotUpdatedAt)
            appliedChange = true
        }

        if appliedChange {
            for day in Set(tasksByDay.keys) {
                carryOverIfNeeded(to: day)
            }
        }

        UserDefaults.standard.set(updatedAt, forKey: widgetSyncKey)
    }

    func refreshWidgetSnapshot(for date: Date) {
        writeWidgetSnapshot(for: date)
    }

    private func writeWidgetSnapshot(for date: Date) {
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: date)
        let days = (0...2).compactMap { calendar.date(byAdding: .day, value: $0, to: day) }
        let tasks = days.flatMap { day in
            (tasksByDay[day] ?? []).filter { !$0.isDeleted && $0.reminderID == nil }
        }
        let widgetTasks = tasks.map { task in
            WidgetTask(
                id: task.id,
                title: task.title,
                isCompleted: task.isCompleted,
                priority: task.priority.rawValue,
                dueDate: task.dueDate
            )
        }
        let snapshot = WidgetTaskSnapshot(date: day, tasks: widgetTasks)
        WidgetSharedStore.writeTaskSnapshot(snapshot)
    }

    func updateReminderTasks(_ tasksByDay: [Date: [Task]]) {
        reminderTasksByDay = tasksByDay
        writeWidgetSnapshot(for: Date())
    }

    func resetAllData() {
        tasksByDay = [:]
        notesByDay = [:]
        reminderTasksByDay = [:]
        recentCompletionTimes = [:]
        dismissedSuggestions = [:]
        UserDefaults.standard.removeObject(forKey: storageKey)
        UserDefaults.standard.removeObject(forKey: notesStorageKey)
        UserDefaults.standard.removeObject(forKey: suggestionDismissKey)
        UserDefaults.standard.removeObject(forKey: widgetSyncKey)
        let today = Calendar.current.startOfDay(for: Date())
        WidgetSharedStore.writeTaskSnapshot(WidgetTaskSnapshot(date: today, tasks: []))
    }

    private func combinedTasks(for day: Date) -> [Task] {
        let local = (tasksByDay[day] ?? []).filter { !$0.isDeleted }
        let reminders = reminderTasksByDay[day] ?? []
        let completedToday = tasksByDay.values
            .flatMap { $0 }
            .filter {
                !$0.isDeleted &&
                $0.isCompleted &&
                Calendar.current.isDate($0.updatedAt, inSameDayAs: day)
            }

        func taskKey(for task: Task) -> String {
            if let reminderID = task.reminderID {
                return "reminder:\(reminderID)"
            }
            if let lineageID = task.lineageID {
                return "lineage:\(lineageID.uuidString)"
            }
            return "task:\(task.id.uuidString)"
        }

        var merged: [String: Task] = [:]

        for task in completedToday {
            merged[taskKey(for: task)] = task
        }
        for task in reminders {
            merged[taskKey(for: task)] = task
        }
        for task in local {
            merged[taskKey(for: task)] = task
        }

        return Array(merged.values)
    }

    private func createNextRecurringTask(from task: Task) {
        let calendar = Calendar.current
        guard let repeatRule = task.repeatRule,
              let recurrenceID = task.recurrenceID,
              let anchor = task.repeatAnchorDate.map({ calendar.startOfDay(for: $0) }) else { return }

        let completionDay = calendar.startOfDay(for: task.date)
        let nextDay = latestScheduledOccurrence(after: anchor, rule: repeatRule, upTo: completionDay)
            ?? nextOccurrenceDate(from: anchor, rule: repeatRule)
        guard let nextDay else { return }
        let nextDueDate = dueDateForNextOccurrence(from: task, nextAnchorDate: nextDay)

        if recurringTaskExists(recurrenceID: recurrenceID, anchorDate: nextDay) {
            return
        }

        var nextTasks = tasksByDay[nextDay] ?? []
        let now = Date()
        nextTasks.append(
            Task(
                title: task.title,
                priority: task.priority,
                isCompleted: false,
                date: nextDay,
                isCarriedOver: false,
                createdAt: now,
                dueDate: nextDueDate,
                dueTimeEnabled: task.dueTimeEnabled,
                repeatRule: repeatRule,
                repeatAnchorDate: nextDay,
                recurrenceID: recurrenceID,
                lineageID: UUID(),
                reminderID: nil,
                reminderListName: nil,
                updatedAt: now,
                isDeleted: false
            )
        )
        tasksByDay[nextDay] = nextTasks
    }

    private func nextOccurrenceDate(from date: Date, rule: Task.RepeatRule) -> Date? {
        switch rule {
        case .daily:
            return Calendar.current.date(byAdding: .day, value: 1, to: date)
        case .weekly:
            return Calendar.current.date(byAdding: .day, value: 7, to: date)
        case .monthly:
            return Calendar.current.date(byAdding: .month, value: 1, to: date)
        case .yearly:
            return Calendar.current.date(byAdding: .year, value: 1, to: date)
        }
    }

    private func ensureRecurringTasksExist(for day: Date) {
        let targetDay = Calendar.current.startOfDay(for: day)
        let allTasks = tasksByDay.values.flatMap { $0 }
        let recurringTasks = allTasks.filter {
            !$0.isDeleted &&
            $0.reminderID == nil &&
            $0.repeatRule != nil &&
            $0.recurrenceID != nil &&
            $0.repeatAnchorDate != nil
        }

        guard !recurringTasks.isEmpty else { return }

        let grouped = Dictionary(grouping: recurringTasks, by: { $0.recurrenceID! })
        var createdTasks: [(Date, Task)] = []

        for (recurrenceID, tasks) in grouped {
            let openTasks = tasks.filter { !$0.isCompleted }
            if !openTasks.isEmpty {
                continue
            }

            guard let latestTask = tasks.max(by: { recurringAnchorDate(for: $0) < recurringAnchorDate(for: $1) }),
                  let repeatRule = latestTask.repeatRule else { continue }

            guard let nextAnchor = latestScheduledOccurrence(after: recurringAnchorDate(for: latestTask), rule: repeatRule, upTo: targetDay) else {
                continue
            }

            if recurringTaskExists(recurrenceID: recurrenceID, anchorDate: nextAnchor) {
                continue
            }

            let now = Date()
            let nextTask = Task(
                title: latestTask.title,
                priority: latestTask.priority,
                isCompleted: false,
                date: nextAnchor,
                isCarriedOver: false,
                createdAt: now,
                dueDate: dueDateForNextOccurrence(from: latestTask, nextAnchorDate: nextAnchor),
                dueTimeEnabled: latestTask.dueTimeEnabled,
                repeatRule: repeatRule,
                repeatAnchorDate: nextAnchor,
                recurrenceID: recurrenceID,
                lineageID: UUID(),
                reminderID: nil,
                reminderListName: nil,
                updatedAt: now,
                isDeleted: false
            )
            createdTasks.append((nextAnchor, nextTask))
        }

        guard !createdTasks.isEmpty else { return }
        for (dayKey, task) in createdTasks {
            var tasks = tasksByDay[dayKey] ?? []
            tasks.append(task)
            tasksByDay[dayKey] = tasks
        }
    }

    private func recurringTaskExists(recurrenceID: UUID, anchorDate: Date) -> Bool {
        let normalizedAnchor = Calendar.current.startOfDay(for: anchorDate)
        return tasksByDay.values
            .flatMap { $0 }
            .contains {
                !$0.isDeleted &&
                $0.recurrenceID == recurrenceID &&
                Calendar.current.isDate(recurringAnchorDate(for: $0), inSameDayAs: normalizedAnchor)
            }
    }

    private func recurringAnchorDate(for task: Task) -> Date {
        Calendar.current.startOfDay(for: task.repeatAnchorDate ?? task.date)
    }

    private func latestScheduledOccurrence(after anchor: Date, rule: Task.RepeatRule, upTo targetDay: Date) -> Date? {
        let calendar = Calendar.current
        guard var candidate = nextOccurrenceDate(from: calendar.startOfDay(for: anchor), rule: rule) else { return nil }
        candidate = calendar.startOfDay(for: candidate)
        guard candidate <= targetDay else { return nil }

        while let next = nextOccurrenceDate(from: candidate, rule: rule) {
            let nextDay = calendar.startOfDay(for: next)
            guard nextDay <= targetDay else { break }
            candidate = nextDay
        }

        return candidate
    }

    private func dueDateForNextOccurrence(from task: Task, nextAnchorDate: Date) -> Date? {
        guard let dueDate = task.dueDate else { return nil }
        let calendar = Calendar.current
        let currentAnchor = recurringAnchorDate(for: task)
        let currentDueDate = calendar.startOfDay(for: dueDate)
        let dayDelta = calendar.dateComponents([.day], from: currentAnchor, to: currentDueDate).day ?? 0
        guard let shiftedDate = calendar.date(byAdding: .day, value: dayDelta, to: nextAnchorDate) else { return nil }
        guard task.dueTimeEnabled else { return calendar.startOfDay(for: shiftedDate) }
        let timeComponents = calendar.dateComponents([.hour, .minute, .second], from: dueDate)
        return calendar.date(bySettingHour: timeComponents.hour ?? 0, minute: timeComponents.minute ?? 0, second: timeComponents.second ?? 0, of: shiftedDate)
    }

    private func legacyLineageKey(for task: Task) -> String {
        let dueDateKey = task.dueDate.map { dayFormatter.string(from: Calendar.current.startOfDay(for: $0)) } ?? "none"
        let repeatKey = task.repeatRule?.rawValue ?? "none"
        let createdAtKey = ISO8601DateFormatter().string(from: task.createdAt)
        let recurrenceKey = task.recurrenceID?.uuidString ?? "none"
        let anchorKey = task.repeatAnchorDate.map { dayFormatter.string(from: Calendar.current.startOfDay(for: $0)) } ?? "none"
        return [task.title, task.priority.rawValue, createdAtKey, dueDateKey, repeatKey, recurrenceKey, anchorKey].joined(separator: "|")
    }

    private func updateTaskLineage(
        for taskID: UUID,
        on date: Date,
        fallbackTask: Task? = nil,
        updatedAt: Date,
        mutate: (inout Task) -> Void
    ) -> Task? {
        let day = Calendar.current.startOfDay(for: date)
        let sourceTask: Task
        if let fallbackTask {
            sourceTask = fallbackTask
        } else {
            guard let task = tasksByDay[day]?.first(where: { $0.id == taskID }) else { return nil }
            sourceTask = task
        }

        guard sourceTask.reminderID == nil else { return nil }
        let lineageID = sourceTask.lineageID ?? sourceTask.id
        var updatedStore = tasksByDay
        var updatedTarget: Task? = nil
        var didChange = false

        for (dayKey, tasks) in tasksByDay {
            var dayTasks = tasks
            var dayDidChange = false
            for index in dayTasks.indices {
                guard dayTasks[index].reminderID == nil else { continue }
                let candidateLineage = dayTasks[index].lineageID ?? dayTasks[index].id
                guard candidateLineage == lineageID else { continue }
                mutate(&dayTasks[index])
                dayTasks[index].lineageID = lineageID
                dayTasks[index].updatedAt = updatedAt
                if dayTasks[index].id == taskID {
                    updatedTarget = dayTasks[index]
                }
                dayDidChange = true
            }
            if dayDidChange {
                updatedStore[dayKey] = dayTasks
                didChange = true
            }
        }

        if didChange {
            tasksByDay = updatedStore
        }

        return updatedTarget ?? updatedStore[day]?.first(where: { $0.id == taskID })
    }

    private func replaceTaskLineage(
        for taskID: UUID,
        on date: Date,
        fallbackTask: Task? = nil,
        updatedAt: Date,
        transform: (Task) -> Task
    ) -> Task? {
        let day = Calendar.current.startOfDay(for: date)
        let sourceTask: Task
        if let fallbackTask {
            sourceTask = fallbackTask
        } else {
            guard let task = tasksByDay[day]?.first(where: { $0.id == taskID }) else { return nil }
            sourceTask = task
        }

        guard sourceTask.reminderID == nil else { return nil }
        let lineageID = sourceTask.lineageID ?? sourceTask.id
        var updatedStore = tasksByDay
        var updatedTarget: Task? = nil
        var didChange = false

        for (dayKey, tasks) in tasksByDay {
            var dayTasks = tasks
            var dayDidChange = false
            for index in dayTasks.indices {
                guard dayTasks[index].reminderID == nil else { continue }
                let candidateLineage = dayTasks[index].lineageID ?? dayTasks[index].id
                guard candidateLineage == lineageID else { continue }
                var replaced = transform(dayTasks[index])
                replaced.lineageID = lineageID
                replaced.updatedAt = updatedAt
                dayTasks[index] = replaced
                if replaced.id == taskID {
                    updatedTarget = replaced
                }
                dayDidChange = true
            }
            if dayDidChange {
                updatedStore[dayKey] = dayTasks
                didChange = true
            }
        }

        if didChange {
            tasksByDay = updatedStore
        }

        return updatedTarget ?? updatedStore[day]?.first(where: { $0.id == taskID })
    }

    func loadSampleTasks() {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        let nextWeek = calendar.date(byAdding: .day, value: 6, to: today) ?? today
        let twoWeeksAgo = calendar.date(byAdding: .day, value: -12, to: today) ?? today
        let twoDaysOut = calendar.date(byAdding: .day, value: 2, to: today) ?? today
        let threeDaysOut = calendar.date(byAdding: .day, value: 3, to: today) ?? today
        let nextWeekend = calendar.date(byAdding: .day, value: 5, to: today) ?? today

        let tasksToday: [Task] = [
            Task(title: "Finalize launch checklist", priority: .high, date: today, createdAt: twoWeeksAgo, dueDate: yesterday),
            Task(title: "Design review feedback", priority: .important, date: today, createdAt: twoWeeksAgo, dueDate: today),
            Task(title: "Email sponsor deck", priority: .high, date: today, createdAt: yesterday, dueDate: tomorrow),
            Task(title: "Refill water", priority: .nice, date: today, createdAt: today, dueDate: nil),
            Task(title: "Team standup notes", priority: .important, isCompleted: true, date: today, createdAt: yesterday, dueDate: nil),
            Task(title: "Plan weekend hike", priority: .nice, date: today, createdAt: yesterday, dueDate: nextWeek),
            Task(title: "Evening stretch routine", priority: .nice, date: today, createdAt: today, dueDate: nil),
            Task(title: "Review inbox triage", priority: .important, date: today, createdAt: today, dueDate: today),
            Task(title: "Pack gym bag", priority: .nice, date: today, createdAt: today, dueDate: tomorrow)
        ]

        let tasksTomorrow: [Task] = [
            Task(title: "Sprint planning", priority: .high, date: tomorrow, createdAt: today, dueDate: tomorrow),
            Task(title: "Book studio time", priority: .important, date: tomorrow, createdAt: today, dueDate: nextWeek),
            Task(title: "Grocery run", priority: .nice, date: tomorrow, createdAt: today, dueDate: nil),
            Task(title: "Send follow-up notes", priority: .important, date: tomorrow, createdAt: today, dueDate: twoDaysOut),
            Task(title: "Evening cookout prep", priority: .nice, date: tomorrow, createdAt: today, dueDate: tomorrow)
        ]

        let tasksTwoDaysOut: [Task] = [
            Task(title: "Podcast recording", priority: .important, date: twoDaysOut, createdAt: today, dueDate: twoDaysOut),
            Task(title: "Pick up prescriptions", priority: .high, date: twoDaysOut, createdAt: today, dueDate: twoDaysOut),
            Task(title: "Evening walk plan", priority: .nice, date: twoDaysOut, createdAt: today, dueDate: nil)
        ]

        let tasksThreeDaysOut: [Task] = [
            Task(title: "Design system cleanup", priority: .important, date: threeDaysOut, createdAt: today, dueDate: threeDaysOut),
            Task(title: "Book weekend tickets", priority: .nice, date: threeDaysOut, createdAt: today, dueDate: nextWeekend),
            Task(title: "Schedule dentist appointment", priority: .high, date: threeDaysOut, createdAt: today, dueDate: nextWeek),
            Task(title: "Evening wind-down checklist", priority: .nice, date: threeDaysOut, createdAt: today, dueDate: nil)
        ]

        let tasksNextWeek: [Task] = [
            Task(title: "Quarterly roadmap draft", priority: .high, date: nextWeek, createdAt: today, dueDate: nextWeek),
            Task(title: "Send client update", priority: .important, date: nextWeek, createdAt: today, dueDate: nextWeek),
            Task(title: "Pick new focus playlist", priority: .nice, date: nextWeek, createdAt: today, dueDate: nil),
            Task(title: "Evening meal prep", priority: .important, date: nextWeek, createdAt: today, dueDate: nextWeek),
            Task(title: "Finalize travel checklist", priority: .high, date: nextWeek, createdAt: today, dueDate: nextWeek)
        ]

        tasksByDay = [
            today: tasksToday,
            tomorrow: tasksTomorrow,
            twoDaysOut: tasksTwoDaysOut,
            threeDaysOut: tasksThreeDaysOut,
            nextWeek: tasksNextWeek
        ]
        dismissedSuggestions = [:]
    }
}
