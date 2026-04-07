import Foundation
import SwiftUI
import WidgetKit
import UIKit

enum WidgetSharedStore {
    static let appGroupID = "group.com.jgarrett.clearday.shared"

    static let focusStateKey = "WidgetSharedStore.focusState.v1"
    static let focusStateUpdatedKey = "WidgetSharedStore.focusState.updated.v1"
    static let taskSnapshotKey = "WidgetSharedStore.taskSnapshot.v1"
    static let taskSnapshotUpdatedKey = "WidgetSharedStore.taskSnapshot.updated.v1"
    static let calendarSnapshotKey = "WidgetSharedStore.calendarSnapshot.v1"
    static let calendarSnapshotUpdatedKey = "WidgetSharedStore.calendarSnapshot.updated.v1"

    static let focusWidgetKind = "ClearDayFocusWidget"
    static let tasksWidgetKind = "ClearDayTasksWidget"
    static let calendarWidgetKind = "ClearDayCalendarWidget"

    private static var sharedDefaults: UserDefaults? {
        UserDefaults(suiteName: appGroupID)
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    static func readFocusState() -> WidgetFocusState? {
        guard let data = sharedDefaults?.data(forKey: focusStateKey) else { return nil }
        return try? decoder.decode(WidgetFocusState.self, from: data)
    }

    static func writeFocusState(
        isRunning: Bool,
        endTimestamp: Double,
        remainingSeconds: Int,
        totalSeconds: Int,
        title: String?
    ) {
        let state = WidgetFocusState(
            isRunning: isRunning,
            endTimestamp: endTimestamp,
            remainingSeconds: remainingSeconds,
            totalSeconds: totalSeconds,
            title: title
        )
        writeFocusState(state)
    }

    static func writeFocusState(_ state: WidgetFocusState) {
        guard let data = try? encoder.encode(state) else { return }
        sharedDefaults?.set(data, forKey: focusStateKey)
        sharedDefaults?.set(Date().timeIntervalSince1970, forKey: focusStateUpdatedKey)
        reloadFocusWidgets()
    }

    static func focusStateUpdatedAt() -> Date? {
        let timestamp = sharedDefaults?.double(forKey: focusStateUpdatedKey) ?? 0
        return timestamp > 0 ? Date(timeIntervalSince1970: timestamp) : nil
    }

    static func readTaskSnapshot() -> WidgetTaskSnapshot? {
        guard let data = sharedDefaults?.data(forKey: taskSnapshotKey) else { return nil }
        return try? decoder.decode(WidgetTaskSnapshot.self, from: data)
    }

    static func writeTaskSnapshot(_ snapshot: WidgetTaskSnapshot) {
        guard let data = try? encoder.encode(snapshot) else { return }
        sharedDefaults?.set(data, forKey: taskSnapshotKey)
        sharedDefaults?.set(Date().timeIntervalSince1970, forKey: taskSnapshotUpdatedKey)
        reloadTaskWidgets()
    }

    static func taskSnapshotUpdatedAt() -> Date? {
        let timestamp = sharedDefaults?.double(forKey: taskSnapshotUpdatedKey) ?? 0
        return timestamp > 0 ? Date(timeIntervalSince1970: timestamp) : nil
    }

    static func readCalendarSnapshot() -> WidgetCalendarSnapshot? {
        guard let data = sharedDefaults?.data(forKey: calendarSnapshotKey) else { return nil }
        return try? decoder.decode(WidgetCalendarSnapshot.self, from: data)
    }

    static func writeCalendarSnapshot(_ snapshot: WidgetCalendarSnapshot) {
        guard let data = try? encoder.encode(snapshot) else { return }
        sharedDefaults?.set(data, forKey: calendarSnapshotKey)
        sharedDefaults?.set(Date().timeIntervalSince1970, forKey: calendarSnapshotUpdatedKey)
        reloadCalendarWidgets()
    }

    static func calendarSnapshotUpdatedAt() -> Date? {
        let timestamp = sharedDefaults?.double(forKey: calendarSnapshotUpdatedKey) ?? 0
        return timestamp > 0 ? Date(timeIntervalSince1970: timestamp) : nil
    }

    static func reloadFocusWidgets() {
        WidgetCenter.shared.reloadTimelines(ofKind: focusWidgetKind)
    }

    static func reloadTaskWidgets() {
        WidgetCenter.shared.reloadTimelines(ofKind: tasksWidgetKind)
    }

    static func reloadCalendarWidgets() {
        WidgetCenter.shared.reloadTimelines(ofKind: calendarWidgetKind)
    }

    static func reloadAllWidgets() {
        WidgetCenter.shared.reloadAllTimelines()
    }

    static func rgbaComponents(from color: Color) -> [Double] {
        let uiColor = UIColor(color)
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        uiColor.getRed(&r, green: &g, blue: &b, alpha: &a)
        return [Double(r), Double(g), Double(b), Double(a)]
    }

    static func color(from components: [Double]) -> Color {
        let r = components.count > 0 ? components[0] : 0
        let g = components.count > 1 ? components[1] : 0
        let b = components.count > 2 ? components[2] : 0
        let a = components.count > 3 ? components[3] : 1
        return Color(.sRGB, red: r, green: g, blue: b, opacity: a)
    }
}

struct WidgetFocusState: Codable {
    let isRunning: Bool
    let endTimestamp: Double
    let remainingSeconds: Int
    let totalSeconds: Int
    let title: String?
}

struct WidgetTaskSnapshot: Codable {
    let date: Date
    var tasks: [WidgetTask]
}

struct WidgetTask: Codable, Identifiable {
    let id: UUID
    let title: String
    var isCompleted: Bool
    let priority: String
    let dueDate: Date?
}

struct WidgetCalendarSnapshot: Codable {
    let date: Date
    let events: [WidgetEvent]
}

struct WidgetEvent: Codable, Identifiable {
    let id: UUID
    let title: String
    let startDate: Date
    let endDate: Date
    let colorComponents: [Double]
    let location: String?
    let calendarName: String?
}
