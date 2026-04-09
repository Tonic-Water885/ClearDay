import Foundation
import CloudKit
import SwiftUI
import Combine

@MainActor
final class CloudSyncManager: ObservableObject {
    private enum RecordType {
        static let task = "CDTask"
        static let note = "CDTaskNote"
        static let localEvent = "CDLocalEvent"
        static let legacyTask = "Task"
        static let legacyLocalEvent = "LocalEvent"
    }

    private enum Zone {
        static let sync = "ClearDaySync"
    }

    @Published var statusMessage: String? = nil
    @Published var isSyncing: Bool = false
    @Published var hasPendingChanges: Bool = false
    @Published var lastSyncDate: Date? = nil
    @Published var lastSyncSummary: String? = nil
    @Published var lastSyncError: String? = nil
    @Published var lastSyncPhase: String? = nil
    @Published var lastAccountStatus: String? = nil
    private enum Keys {
        static let syncEnabled = "syncEnabled"
        static let syncTasksEnabled = "syncTasksEnabled"
        static let syncEventsEnabled = "syncEventsEnabled"
        static let lastSyncTime = "cloudSync.lastSyncTime"
        static let lastSyncedTaskIDs = "cloudSync.lastSyncedTaskIDs"
        static let lastSyncedEventIDs = "cloudSync.lastSyncedEventIDs"
    }

    nonisolated static let containerIdentifier = "iCloud.com.jgarrett.clearday"
    private let container: CKContainer
    private let database: CKDatabase
    private let syncZoneID = CKRecordZone.ID(zoneName: Zone.sync, ownerName: CKCurrentUserDefaultName)
    private var preferredTaskRecordType = RecordType.task
    private let preferredTaskNoteRecordType = RecordType.note
    private var preferredLocalEventRecordType = RecordType.localEvent

    private weak var taskStore: TaskStore?
    private weak var localEventStore: LocalEventStore?
    private var syncTask: _Concurrency.Task<Void, Never>? 
    private var statusToken: UUID?
    private var cancellables = Set<AnyCancellable>()
    private var isApplyingRemoteChanges = false
    private var hasCompletedInitialSync = false

    private enum SyncMode {
        case full
        case pushOnly
    }

    init(container: CKContainer = CKContainer(identifier: CloudSyncManager.containerIdentifier)) {
        self.container = container
        self.database = container.privateCloudDatabase
    }

    func configure(taskStore: TaskStore, localEventStore: LocalEventStore) {
        self.taskStore = taskStore
        self.localEventStore = localEventStore
        hasCompletedInitialSync = false
        observeLocalChanges()
    }

    func syncIfNeeded() {
        syncTask?.cancel()
        syncTask = _Concurrency.Task {
            await performSync(reportStatus: false, mode: .full)
        }
    }

    func syncNow() {
        syncTask?.cancel()
        syncTask = _Concurrency.Task {
            await performSync(reportStatus: true, mode: .full)
        }
    }

    func seedDevelopmentSchema() {
        syncTask?.cancel()
        syncTask = _Concurrency.Task {
            await seedSchemaInternal()
        }
    }

    func resetAllData() async {
        syncTask?.cancel()
        hasPendingChanges = false
        hasCompletedInitialSync = false
        isApplyingRemoteChanges = false

        do {
            let accountStatus = try await container.accountStatus()
            lastAccountStatus = accountStatusLabel(accountStatus)
            if accountStatus == .available {
                let taskRecords = try await fetchAllTaskRecords()
                let noteRecords = try await fetchAllTaskNotes()
                let eventRecords = try await fetchAllEventRecords()
                let recordNames = taskRecords.map(\.recordID.recordName) + noteRecords.map(\.recordID.recordName) + eventRecords.map(\.recordID.recordName)
                if !recordNames.isEmpty {
                    try await deleteRecords(recordNames: recordNames)
                }
            }
        } catch {
            debugPrint("CloudSync reset error:", error)
        }

        clearSyncMetadata()
    }

    private func observeLocalChanges() {
        cancellables.removeAll()

        taskStore?.objectWillChange
            .debounce(for: .milliseconds(600), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                self?.hasPendingChanges = true
                self?.scheduleAutoSync()
            }
            .store(in: &cancellables)

        localEventStore?.objectWillChange
            .debounce(for: .milliseconds(600), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                self?.hasPendingChanges = true
                self?.scheduleAutoSync()
            }
            .store(in: &cancellables)
    }

    private func scheduleAutoSync() {
        guard isSyncEnabled, hasCompletedInitialSync, !isSyncing, !isApplyingRemoteChanges else { return }
        syncTask?.cancel()
        syncTask = _Concurrency.Task {
            try? await _Concurrency.Task.sleep(nanoseconds: 600_000_000)
            await performSync(reportStatus: false, mode: .pushOnly)
        }
    }

    private func seedSchemaInternal() async {
        await MainActor.run { isSyncing = true }
        defer {
            DispatchQueue.main.async { [weak self] in
                self?.isSyncing = false
            }
        }

        do {
            let accountStatus = try await container.accountStatus()
            lastAccountStatus = accountStatusLabel(accountStatus)
            guard accountStatus == .available else {
                setStatus("Sync unavailable")
                return
            }

            try await ensureSyncZoneExists()

            let now = Date()
            let day = Calendar.current.startOfDay(for: now)
            let recurringSeedTask = Task(
                id: UUID(),
                title: "Seed Task",
                priority: .high,
                isCompleted: false,
                date: day,
                isCarriedOver: false,
                createdAt: now,
                dueDate: Calendar.current.date(byAdding: .day, value: 1, to: now),
                repeatRule: .daily,
                repeatAnchorDate: day,
                recurrenceID: UUID(),
                lineageID: UUID(),
                updatedAt: now,
                isDeleted: false
            )
            let reminderSeedTask = Task(
                id: UUID(),
                title: "Seed Reminder Task",
                priority: .important,
                isCompleted: false,
                date: day,
                isCarriedOver: false,
                createdAt: now,
                reminderID: "SeedReminder",
                reminderListName: "Seed List",
                updatedAt: now,
                isDeleted: false
            )
            let seedEvent = DayEvent(
                id: UUID(),
                date: day,
                startMinutes: 60,
                durationMinutes: 30,
                category: "Seed",
                title: "Seed Event",
                detail: "Seed detail",
                location: "Seed location",
                calendarName: "Seed calendar",
                repeatRule: "none",
                color: .blue,
                seriesID: UUID(),
                isLocal: true,
                updatedAt: now,
                isDeleted: false
            )
            let seedNote = TaskDayNote(
                date: day,
                text: "Seed note",
                updatedAt: now,
                isDeleted: false
            )

            try await upsert(records: [
                record(for: recurringSeedTask, recordType: preferredTaskRecordType),
                record(for: reminderSeedTask, recordType: preferredTaskRecordType),
                record(for: seedNote),
                record(for: seedEvent, recordType: preferredLocalEventRecordType)
            ])
            setStatus("Seeded schema")
        } catch {
            setStatus(statusMessage(for: error))
            debugPrint("CloudSync seed error:", error)
        }
    }

    private func performSync(reportStatus: Bool, mode: SyncMode) async {
        guard isSyncEnabled else {
            if reportStatus {
                setStatus("Sync unavailable")
            }
            return
        }

        await MainActor.run { isSyncing = true }
        defer {
            DispatchQueue.main.async { [weak self] in
                self?.isSyncing = false
            }
        }

        do {
            let accountStatus = try await container.accountStatus()
            lastAccountStatus = accountStatusLabel(accountStatus)
            guard accountStatus == .available else {
                if reportStatus {
                    setStatus("Sync unavailable")
                }
                return
            }

            try await ensureSyncZoneExists()

            var pushedTasks = 0
            var pulledTasks = 0
            var pushedEvents = 0
            var pulledEvents = 0

            if mode == .full {
                if isTasksSyncEnabled {
                    pulledTasks = try await runSyncPhase("Pull tasks") {
                        try await pullTasks()
                    }
                }
                if isEventsSyncEnabled {
                    pulledEvents = try await runSyncPhase("Pull events") {
                        try await pullEvents()
                    }
                }
            }

            if isTasksSyncEnabled {
                pushedTasks = try await runSyncPhase("Push tasks") {
                    try await pushTasks()
                }
                let currentTaskIDs = dedupeTasks(taskStore?.localTasksForSync() ?? []).map { $0.id.uuidString }
                try await runSyncPhase("Delete removed tasks") {
                    try await deleteRemovedRecords(currentIDs: currentTaskIDs, key: Keys.lastSyncedTaskIDs)
                }
            }

            if isEventsSyncEnabled {
                pushedEvents = try await runSyncPhase("Push events") {
                    try await pushEvents()
                }
                let currentEventIDs = localEventStore?.localEventsForSync().map { $0.id.uuidString } ?? []
                try await runSyncPhase("Delete removed events") {
                    try await deleteRemovedRecords(currentIDs: currentEventIDs, key: Keys.lastSyncedEventIDs)
                }
            }

            updateLastSyncedIDs()
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Keys.lastSyncTime)
            lastSyncDate = Date()
            lastSyncError = nil
            lastSyncPhase = nil
            if mode == .full {
                hasCompletedInitialSync = true
            }
            if mode == .full {
                lastSyncSummary = "Tasks \(pushedTasks)↑ \(pulledTasks)↓ • Events \(pushedEvents)↑ \(pulledEvents)↓"
            } else {
                lastSyncSummary = "Uploaded \(pushedTasks + pushedEvents)"
            }
            hasPendingChanges = false
            if reportStatus {
                setStatus("Synced")
            }
        } catch {
            if reportStatus {
                setStatus(statusMessage(for: error))
            }
            lastSyncError = detailedErrorMessage(error)
            lastSyncSummary = nil
            debugPrint("CloudSync error:", error)
        }
    }

    private var isSyncEnabled: Bool {
        UserDefaults.standard.bool(forKey: Keys.syncEnabled)
    }

    private var isTasksSyncEnabled: Bool {
        UserDefaults.standard.object(forKey: Keys.syncTasksEnabled) as? Bool ?? true
    }

    private var isEventsSyncEnabled: Bool {
        UserDefaults.standard.object(forKey: Keys.syncEventsEnabled) as? Bool ?? true
    }

    private func pushTasks() async throws -> Int {
        guard let taskStore else { return 0 }
        let tasks = dedupeTasks(taskStore.localTasksForSync())
        try await upsertTaskRecords(tasks)
        try await upsertTaskNoteRecords(taskStore.localNotesForSync())
        return tasks.count
    }

    private func pullTasks() async throws -> Int {
        guard let taskStore else { return 0 }
        let records = try await fetchAllTaskRecords()
        let tasks = records.compactMap { task(from: $0) }
        let notes = try await fetchAllTaskNotes().compactMap { note(from: $0) }
        isApplyingRemoteChanges = true
        taskStore.reconcileSyncedTasks(tasks)
        taskStore.reconcileSyncedNotes(notes)
        isApplyingRemoteChanges = false
        return tasks.count
    }

    private func pushEvents() async throws -> Int {
        guard let localEventStore else { return 0 }
        let events = localEventStore.localEventsForSync()
        try await upsertLocalEventRecords(events)
        return events.count
    }

    private func pullEvents() async throws -> Int {
        guard let localEventStore else { return 0 }
        let records = try await fetchAllEventRecords()
        let events = records.compactMap { localEvent(from: $0) }
        isApplyingRemoteChanges = true
        localEventStore.replaceSyncedEvents(events)
        isApplyingRemoteChanges = false
        return events.count
    }

    private func upsert(records: [CKRecord]) async throws {
        let uniqueRecords = uniqueRecords(records)
        guard !uniqueRecords.isEmpty else { return }
        let batches = uniqueRecords.chunked(into: 200)
        for batch in batches {
            try await modifyWithConflictResolution(records: batch)
        }
    }

    private func upsertTaskRecords(_ tasks: [Task]) async throws {
        guard !tasks.isEmpty else { return }
        do {
            try await upsert(records: tasks.map { record(for: $0, recordType: preferredTaskRecordType) })
        } catch {
            guard shouldFallbackRecordType(error), preferredTaskRecordType != RecordType.legacyTask else {
                throw error
            }
            preferredTaskRecordType = RecordType.legacyTask
            try await upsert(records: tasks.map { record(for: $0, recordType: preferredTaskRecordType) })
        }
    }

    private func upsertTaskNoteRecords(_ notes: [TaskDayNote]) async throws {
        guard !notes.isEmpty else { return }
        try await upsert(records: notes.map(record(for:)))
    }

    private func upsertLocalEventRecords(_ events: [DayEvent]) async throws {
        guard !events.isEmpty else { return }
        do {
            try await upsert(records: events.map { record(for: $0, recordType: preferredLocalEventRecordType) })
        } catch {
            guard shouldFallbackRecordType(error), preferredLocalEventRecordType != RecordType.legacyLocalEvent else {
                throw error
            }
            preferredLocalEventRecordType = RecordType.legacyLocalEvent
            try await upsert(records: events.map { record(for: $0, recordType: preferredLocalEventRecordType) })
        }
    }

    private func modifyWithConflictResolution(records: [CKRecord]) async throws {
        guard !records.isEmpty else { return }

        var retryRecords: [CKRecord] = []
        let recordByName = Dictionary(uniqueKeysWithValues: records.map { ($0.recordID.recordName, $0) })

        let operation = CKModifyRecordsOperation(recordsToSave: records, recordIDsToDelete: nil)
        operation.savePolicy = .changedKeys
        operation.isAtomic = false

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let handleConflict: (CKRecord.ID, Error) -> Void = { recordID, error in
                guard let ckError = error as? CKError,
                      ckError.code == .serverRecordChanged,
                      let serverRecord = ckError.serverRecord,
                      let clientRecord = recordByName[recordID.recordName] else { return }
                let serverUpdated = serverRecord["updatedAt"] as? Date ?? .distantPast
                let clientUpdated = clientRecord["updatedAt"] as? Date ?? .distantPast
                if clientUpdated > serverUpdated {
                    let merged = self.applyFields(from: clientRecord, to: serverRecord)
                    retryRecords.append(merged)
                }
            }

            operation.perRecordSaveBlock = { recordID, result in
                guard case .failure(let error) = result else { return }
                handleConflict(recordID, error)
            }

            operation.modifyRecordsResultBlock = { result in
                switch result {
                case .success:
                    continuation.resume(returning: ())
                case .failure(let error):
                    if let ckError = error as? CKError, ckError.code == .invalidArguments {
                        let details = self.invalidRecordDetails(for: records)
                        let enriched = NSError(
                            domain: CKError.errorDomain,
                            code: ckError.errorCode,
                            userInfo: (ckError as NSError).userInfo.merging([
                                NSLocalizedDescriptionKey: "Invalid arguments while saving records",
                                "CloudSyncRecordDetails": details
                            ]) { current, _ in current }
                        )
                        continuation.resume(throwing: enriched)
                    } else {
                        continuation.resume(throwing: error)
                    }
                }
            }

            self.database.add(operation)
        }

        if !retryRecords.isEmpty {
            try await modifyWithConflictResolution(records: retryRecords)
        }
    }

    private func applyFields(from source: CKRecord, to target: CKRecord) -> CKRecord {
        for key in source.allKeys() {
            target[key] = source[key]
        }
        return target
    }

    private func deleteRemovedRecords(currentIDs: [String], key: String) async throws {
        let currentSet = Set(currentIDs)
        let previous = loadIDSet(forKey: key)
        let toDelete = previous.subtracting(currentSet)
        guard !toDelete.isEmpty else { return }
        try await deleteRecords(recordNames: Array(toDelete))
    }

    private func deleteRecords(recordNames: [String]) async throws {
        let ids = recordNames.map { CKRecord.ID(recordName: $0, zoneID: syncZoneID) }
        let batches = ids.chunked(into: 200)
        for batch in batches {
            let _ = try await database.modifyRecords(saving: [], deleting: batch)
        }
    }

    private func fetchAllRecords(recordType: String) async throws -> [CKRecord] {
        let records = try await fetchAllSyncZoneRecords()
        return records.filter { $0.recordType == recordType }
    }

    private func fetchAllSyncZoneRecords() async throws -> [CKRecord] {
        try await withCheckedThrowingContinuation { continuation in
            var collected: [CKRecord] = []
            var zoneError: Error?

            let configuration = CKFetchRecordZoneChangesOperation.ZoneConfiguration(
                previousServerChangeToken: nil,
                resultsLimit: 200,
                desiredKeys: nil
            )
            let operation = CKFetchRecordZoneChangesOperation(
                recordZoneIDs: [syncZoneID],
                configurationsByRecordZoneID: [syncZoneID: configuration]
            )
            operation.fetchAllChanges = true

            operation.recordWasChangedBlock = { _, result in
                if case .success(let record) = result {
                    collected.append(record)
                }
            }

            operation.recordZoneFetchResultBlock = { _, result in
                if case .failure(let error) = result {
                    zoneError = error
                }
            }

            operation.fetchRecordZoneChangesResultBlock = { result in
                switch result {
                case .success:
                    if let zoneError {
                        continuation.resume(throwing: zoneError)
                    } else {
                        continuation.resume(returning: collected)
                    }
                case .failure(let error):
                    continuation.resume(throwing: error)
                }
            }

            database.add(operation)
        }
    }

    private func fetchAllTaskRecords() async throws -> [CKRecord] {
        let (records, resolvedType) = try await fetchAllRecords(preferred: preferredTaskRecordType, fallbacks: [RecordType.task, RecordType.legacyTask])
        preferredTaskRecordType = resolvedType
        return records
    }

    private func fetchAllTaskNotes() async throws -> [CKRecord] {
        try await fetchAllRecords(recordType: preferredTaskNoteRecordType)
    }

    private func fetchAllEventRecords() async throws -> [CKRecord] {
        let (records, resolvedType) = try await fetchAllRecords(preferred: preferredLocalEventRecordType, fallbacks: [RecordType.localEvent, RecordType.legacyLocalEvent])
        preferredLocalEventRecordType = resolvedType
        return records
    }

    private func fetchAllRecords(preferred: String, fallbacks: [String]) async throws -> ([CKRecord], String) {
        let records = try await fetchAllSyncZoneRecords()
        let orderedTypes = [preferred] + fallbacks

        for recordType in orderedTypes {
            let matching = records.filter { $0.recordType == recordType }
            if !matching.isEmpty {
                return (matching, recordType)
            }
        }

        return ([], preferred)
    }

    private func record(for task: Task, recordType: String) -> CKRecord {
        let recordID = CKRecord.ID(recordName: task.id.uuidString, zoneID: syncZoneID)
        let record = CKRecord(recordType: recordType, recordID: recordID)
        record["id"] = task.id.uuidString as NSString
        record["title"] = task.title as NSString
        record["priority"] = task.priority.rawValue as NSString
        record["isCompleted"] = task.isCompleted as NSNumber
        record["date"] = task.date as NSDate
        record["isCarriedOver"] = task.isCarriedOver as NSNumber
        record["createdAt"] = task.createdAt as NSDate
        record["updatedAt"] = task.updatedAt as NSDate
        record["isDeleted"] = task.isDeleted as NSNumber
        if let dueDate = task.dueDate {
            record["dueDate"] = dueDate as NSDate
        }
        if let repeatRule = task.repeatRule {
            record["repeatRule"] = repeatRule.rawValue as NSString
        }
        if let repeatAnchorDate = task.repeatAnchorDate {
            record["repeatAnchorDate"] = repeatAnchorDate as NSDate
        }
        if let recurrenceID = task.recurrenceID {
            record["recurrenceID"] = recurrenceID.uuidString as NSString
        }
        if let lineageID = task.lineageID {
            record["lineageID"] = lineageID.uuidString as NSString
        }
        if let reminderID = task.reminderID {
            record["reminderID"] = reminderID as NSString
        }
        if let reminderListName = task.reminderListName {
            record["reminderListName"] = reminderListName as NSString
        }
        return record
    }

    private func record(for note: TaskDayNote) -> CKRecord {
        let dayKey = dayKey(for: note.date)
        let recordID = CKRecord.ID(recordName: dayKey, zoneID: syncZoneID)
        let record = CKRecord(recordType: RecordType.note, recordID: recordID)
        record["date"] = note.date as NSDate
        record["text"] = note.text as NSString
        record["updatedAt"] = note.updatedAt as NSDate
        record["isDeleted"] = note.isDeleted as NSNumber
        return record
    }

    private func task(from record: CKRecord) -> Task? {
        guard let title = record["title"] as? String,
              let priorityRaw = record["priority"] as? String,
              let priority = Task.Priority(rawValue: priorityRaw),
              let date = record["date"] as? Date,
              let createdAt = record["createdAt"] as? Date
        else { return nil }

        let isCompleted = (record["isCompleted"] as? NSNumber)?.boolValue ?? false
        let isCarriedOver = (record["isCarriedOver"] as? NSNumber)?.boolValue ?? false
        let dueDate = record["dueDate"] as? Date
        let dueTimeEnabled: Bool
        if let storedValue = record["dueTimeEnabled"] as? NSNumber {
            dueTimeEnabled = storedValue.boolValue
        } else if let dueDate {
            dueTimeEnabled = dueDate != Calendar.current.startOfDay(for: dueDate)
        } else {
            dueTimeEnabled = false
        }
        let repeatRule = (record["repeatRule"] as? String).flatMap(Task.RepeatRule.init(rawValue:))
        let repeatAnchorDate = record["repeatAnchorDate"] as? Date
        let recurrenceID = (record["recurrenceID"] as? String).flatMap(UUID.init(uuidString:))
        let lineageID = (record["lineageID"] as? String).flatMap(UUID.init(uuidString:))
        let reminderID = record["reminderID"] as? String
        let reminderListName = record["reminderListName"] as? String
        let updatedAt = record["updatedAt"] as? Date ?? createdAt
        let isDeleted = (record["isDeleted"] as? NSNumber)?.boolValue ?? false

        let id = UUID(uuidString: record.recordID.recordName) ?? UUID()
        return Task(
            id: id,
            title: title,
            priority: priority,
            isCompleted: isCompleted,
            date: date,
            isCarriedOver: isCarriedOver,
            createdAt: createdAt,
            dueDate: dueDate,
            dueTimeEnabled: dueDate == nil ? false : dueTimeEnabled,
            repeatRule: repeatRule,
            repeatAnchorDate: repeatAnchorDate,
            recurrenceID: recurrenceID,
            lineageID: lineageID,
            reminderID: reminderID,
            reminderListName: reminderListName,
            updatedAt: updatedAt,
            isDeleted: isDeleted
        )
    }

    private func note(from record: CKRecord) -> TaskDayNote? {
        guard let date = record["date"] as? Date else { return nil }
        let text = record["text"] as? String ?? ""
        let updatedAt = record["updatedAt"] as? Date ?? date
        let isDeleted = (record["isDeleted"] as? NSNumber)?.boolValue ?? false
        return TaskDayNote(date: date, text: text, updatedAt: updatedAt, isDeleted: isDeleted)
    }

    private func record(for event: DayEvent, recordType: String) -> CKRecord {
        let recordID = CKRecord.ID(recordName: event.id.uuidString, zoneID: syncZoneID)
        let record = CKRecord(recordType: recordType, recordID: recordID)
        record["id"] = event.id.uuidString as NSString
        record["date"] = event.date as NSDate
        record["startMinutes"] = event.startMinutes as NSNumber
        record["durationMinutes"] = event.durationMinutes as NSNumber
        record["category"] = event.category as NSString
        record["title"] = event.title as NSString
        if let detail = event.detail {
            record["detail"] = detail as NSString
        }
        if let location = event.location {
            record["location"] = location as NSString
        }
        if let calendarName = event.calendarName {
            record["calendarName"] = calendarName as NSString
        }
        if let repeatRule = event.repeatRule {
            record["repeatRule"] = repeatRule as NSString
        }
        record["colorHex"] = colorHexString(from: event.color) as NSString
        if let seriesID = event.seriesID?.uuidString {
            record["seriesID"] = seriesID as NSString
        }
        record["isLocal"] = event.isLocal as NSNumber
        record["updatedAt"] = event.updatedAt as NSDate
        record["isDeleted"] = event.isDeleted as NSNumber
        return record
    }

    private func localEvent(from record: CKRecord) -> DayEvent? {
        guard let date = record["date"] as? Date,
              let startMinutes = record["startMinutes"] as? Int,
              let durationMinutes = record["durationMinutes"] as? Int,
              let category = record["category"] as? String,
              let title = record["title"] as? String
        else { return nil }

        let detail = record["detail"] as? String
        let location = record["location"] as? String
        let calendarName = record["calendarName"] as? String
        let repeatRule = record["repeatRule"] as? String
        let seriesID = (record["seriesID"] as? String).flatMap { UUID(uuidString: $0) }
        let color = (record["colorHex"] as? String).flatMap(colorFromHexString) ?? .blue
        let isLocal = (record["isLocal"] as? NSNumber)?.boolValue ?? true
        let updatedAt = record["updatedAt"] as? Date ?? date
        let isDeleted = (record["isDeleted"] as? NSNumber)?.boolValue ?? false

        let id = UUID(uuidString: record.recordID.recordName) ?? UUID()
        return DayEvent(
            id: id,
            date: date,
            startMinutes: startMinutes,
            durationMinutes: durationMinutes,
            category: category,
            title: title,
            detail: detail,
            location: location,
            calendarName: calendarName,
            repeatRule: repeatRule,
            color: color,
            seriesID: seriesID,
            isLocal: isLocal,
            updatedAt: updatedAt,
            isDeleted: isDeleted
        )
    }

    private func colorHexString(from color: Color) -> String {
        let uiColor = UIColor(color)
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        uiColor.getRed(&r, green: &g, blue: &b, alpha: &a)
        let red = Int(round(r * 255))
        let green = Int(round(g * 255))
        let blue = Int(round(b * 255))
        let alpha = Int(round(a * 255))
        return String(format: "%02X%02X%02X%02X", red, green, blue, alpha)
    }

    private func colorFromHexString(_ hex: String) -> Color? {
        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleaned.count == 8, let value = UInt32(cleaned, radix: 16) else { return nil }
        let red = Double((value & 0xFF00_0000) >> 24) / 255.0
        let green = Double((value & 0x00FF_0000) >> 16) / 255.0
        let blue = Double((value & 0x0000_FF00) >> 8) / 255.0
        let alpha = Double(value & 0x0000_00FF) / 255.0
        return Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
    }

    private func setStatus(_ message: String) {
        let token = UUID()
        statusToken = token
        statusMessage = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self, self.statusToken == token else { return }
            self.statusMessage = nil
        }
    }

    private func statusMessage(for error: Error) -> String {
        guard let ckError = error as? CKError else { return "Error syncing" }
        switch ckError.code {
        case .notAuthenticated:
            return "iCloud not signed in"
        case .permissionFailure:
            return "iCloud permission denied"
        case .networkUnavailable, .networkFailure:
            return "No network connection"
        case .serviceUnavailable, .requestRateLimited:
            return "iCloud busy"
        case .zoneNotFound, .unknownItem:
            return "Sync unavailable"
        case .invalidArguments:
            return "Schema mismatch"
        default:
            return "Error syncing"
        }
    }

    private func ensureSyncZoneExists() async throws {
        let results = try await database.recordZones(for: [syncZoneID])
        if case .success = results[syncZoneID] {
            return
        }

        let zone = CKRecordZone(zoneID: syncZoneID)
        _ = try await database.modifyRecordZones(saving: [zone], deleting: [])
    }

    private func dayKey(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar.current
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Calendar.current.startOfDay(for: date))
    }

    private func shouldFallbackRecordType(_ error: Error) -> Bool {
        guard let ckError = error as? CKError else { return false }
        return ckError.code == .unknownItem || ckError.code == .invalidArguments
    }

    private func uniqueRecords(_ records: [CKRecord]) -> [CKRecord] {
        var seen: [String: CKRecord] = [:]
        for record in records {
            seen[record.recordID.recordName] = record
        }
        return Array(seen.values)
    }

    private func updateLastSyncedIDs() {
        if let taskStore, isTasksSyncEnabled {
            let tasks = dedupeTasks(taskStore.localTasksForSync())
            saveIDSet(Set(tasks.map { $0.id.uuidString }), forKey: Keys.lastSyncedTaskIDs)
        }

        if let localEventStore, isEventsSyncEnabled {
            let events = localEventStore.localEventsForSync()
            saveIDSet(Set(events.map { $0.id.uuidString }), forKey: Keys.lastSyncedEventIDs)
        }
    }

    private func loadIDSet(forKey key: String) -> Set<String> {
        let stored = UserDefaults.standard.array(forKey: key) as? [String] ?? []
        return Set(stored)
    }

    private func saveIDSet(_ set: Set<String>, forKey key: String) {
        UserDefaults.standard.set(Array(set), forKey: key)
    }

    private func accountStatusLabel(_ status: CKAccountStatus) -> String {
        switch status {
        case .available: return "Available"
        case .noAccount: return "No account"
        case .restricted: return "Restricted"
        case .couldNotDetermine: return "Unknown"
        case .temporarilyUnavailable: return "Temporarily unavailable"
        @unknown default: return "Unknown"
        }
    }

    private func detailedErrorMessage(_ error: Error) -> String {
        guard let ckError = error as? CKError else { return error.localizedDescription }
        let nsError = ckError as NSError
        let serverMessage = nsError.userInfo["CKErrorServerDescriptionKey"] as? String
        let requestID = nsError.userInfo["CKErrorRequestIDKey"] as? String
        let partials = nsError.userInfo["CKPartialErrorsByItemIDKey"] as? [AnyHashable: Error]
        let recordDetails = nsError.userInfo["CloudSyncRecordDetails"] as? String
        let fetchRecordType = nsError.userInfo["CloudSyncFetchRecordType"] as? String

        var parts: [String] = ["\(ckError.code)"]
        if let fetchRecordType { parts.append("RecordType: \(fetchRecordType)") }
        if let serverMessage { parts.append(serverMessage) }
        if let partials, let first = partials.values.first {
            let detail = (first as NSError).userInfo["CKErrorServerDescriptionKey"] as? String ?? first.localizedDescription
            parts.append("Item: \(detail)")
        }
        if let recordDetails, !recordDetails.isEmpty { parts.append(recordDetails) }
        if let requestID { parts.append("RequestID: \(requestID)") }
        return parts.joined(separator: " • ")
    }

    private func dedupeTasks(_ tasks: [Task]) -> [Task] {
        var seen: [UUID: Task] = [:]
        for task in tasks {
            if let existing = seen[task.id] {
                if task.updatedAt > existing.updatedAt {
                    seen[task.id] = task
                } else if task.updatedAt == existing.updatedAt, task.date > existing.date {
                    seen[task.id] = task
                } else if task.updatedAt == existing.updatedAt,
                          task.date == existing.date,
                          task.createdAt > existing.createdAt {
                    seen[task.id] = task
                }
            } else {
                seen[task.id] = task
            }
        }
        return Array(seen.values)
    }

    private func clearSyncMetadata() {
        UserDefaults.standard.removeObject(forKey: Keys.lastSyncTime)
        UserDefaults.standard.removeObject(forKey: Keys.lastSyncedTaskIDs)
        UserDefaults.standard.removeObject(forKey: Keys.lastSyncedEventIDs)
        lastSyncDate = nil
        lastSyncSummary = nil
        lastSyncError = nil
        lastSyncPhase = nil
        statusMessage = nil
    }

    private func runSyncPhase<T>(_ phase: String, operation: () async throws -> T) async throws -> T {
        lastSyncPhase = phase
        return try await operation()
    }

    private func invalidRecordDetails(for records: [CKRecord]) -> String {
        records.prefix(3).map { record in
            let keys = record.allKeys().sorted().joined(separator: ",")
            return "\(record.recordType)(\(record.recordID.recordName)) [\(keys)]"
        }.joined(separator: " | ")
    }
}

private extension Array {
    func chunked(into size: Int) -> [[Element]] {
        guard size > 0 else { return [self] }
        var result: [[Element]] = []
        var index = startIndex
        while index < endIndex {
            let end = self.index(index, offsetBy: size, limitedBy: endIndex) ?? endIndex
            result.append(Array(self[index..<end]))
            index = end
        }
        return result
    }
}
