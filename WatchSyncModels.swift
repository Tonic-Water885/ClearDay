import Foundation

struct WatchSyncPayload: Codable {
    let isPremiumUnlocked: Bool
    let taskSnapshot: WatchSyncTaskSnapshot?
    let calendarSnapshot: WatchSyncCalendarSnapshot?
}

struct WatchSyncTaskSnapshot: Codable {
    let date: Date
    var tasks: [WatchSyncTask]
}

struct WatchSyncTask: Codable, Identifiable {
    let id: UUID
    var title: String
    var priority: String
    var isCompleted: Bool
    var date: Date
    var createdAt: Date
    var updatedAt: Date
    var dueDate: Date?
    var isDeleted: Bool
}

struct WatchSyncCalendarSnapshot: Codable {
    let date: Date
    let events: [WatchSyncEvent]
}

struct WatchSyncEvent: Codable, Identifiable {
    let id: UUID
    let title: String
    let startDate: Date
    let endDate: Date
    let colorComponents: [Double]
    let location: String?
    let calendarName: String?
}
