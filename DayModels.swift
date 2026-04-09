import SwiftUI
import Combine
import UIKit

struct DaySchedule: Identifiable {
    let id = UUID()
    let date: Date
    let events: [DayEvent]

    func merging(_ otherEvents: [DayEvent]) -> DaySchedule {
        let merged = (events + otherEvents).sorted { $0.startMinutes < $1.startMinutes }
        return DaySchedule(date: date, events: merged)
    }
}

struct DayEvent: Identifiable, Equatable {
    let id: UUID
    let date: Date
    let startMinutes: Int
    let durationMinutes: Int
    let category: String
    let title: String
    let detail: String?
    let location: String?
    let calendarName: String?
    let repeatRule: String?
    let color: Color
    let externalEventIdentifier: String?
    let seriesID: UUID?
    let isLocal: Bool
    let updatedAt: Date
    let isDeleted: Bool

    init(
        id: UUID = UUID(),
        date: Date,
        startMinutes: Int,
        durationMinutes: Int,
        category: String,
        title: String,
        detail: String?,
        location: String?,
        calendarName: String?,
        repeatRule: String?,
        color: Color,
        externalEventIdentifier: String? = nil,
        seriesID: UUID? = nil,
        isLocal: Bool = false,
        updatedAt: Date = Date(),
        isDeleted: Bool = false
    ) {
        self.id = id
        self.date = date
        self.startMinutes = startMinutes
        self.durationMinutes = durationMinutes
        self.category = category
        self.title = title
        self.detail = detail
        self.location = location
        self.calendarName = calendarName
        self.repeatRule = repeatRule
        self.color = color
        self.externalEventIdentifier = externalEventIdentifier
        self.seriesID = seriesID
        self.isLocal = isLocal
        self.updatedAt = updatedAt
        self.isDeleted = isDeleted
    }

    var startHour: Int { startMinutes / 60 }
    var startMinute: Int { startMinutes % 60 }

    static func == (lhs: DayEvent, rhs: DayEvent) -> Bool {
        lhs.id == rhs.id
    }
}

extension DayEvent {
    var durationLabel: String {
        if durationMinutes == 0 {
            return "0m"
        }
        if durationMinutes % 60 == 0 {
            return "\(durationMinutes / 60)h"
        }
        return "\(durationMinutes)m"
    }

    func timeRange(on date: Date) -> String {
        let start = timeString(hour: startHour, minute: startMinute)
        if durationMinutes == 0 {
            return start
        }
        let endTotalMinutes = startHour * 60 + startMinute + durationMinutes
        let endHour = (endTotalMinutes / 60) % 24
        let endMinute = endTotalMinutes % 60
        let end = timeString(hour: endHour, minute: endMinute)
        return "\(start) - \(end)"
    }

    var startTimeLabel: String {
        timeString(hour: startHour, minute: startMinute)
    }

    func startDate(on date: Date) -> Date {
        let calendar = Calendar.current
        var components = calendar.dateComponents([.year, .month, .day], from: date)
        components.hour = startHour
        components.minute = startMinute
        return calendar.date(from: components) ?? date
    }

    func endDate(on date: Date) -> Date {
        let calendar = Calendar.current
        return calendar.date(byAdding: .minute, value: max(durationMinutes, 0), to: startDate(on: date)) ?? date
    }

    func isPast(on date: Date) -> Bool {
        let now = Date()
        return endDate(on: date) < now
    }

    func isCurrent(on date: Date) -> Bool {
        let now = Date()
        let start = startDate(on: date)
        let end = endDate(on: date)
        return start <= now && end > now
    }

    private func timeString(hour: Int, minute: Int) -> String {
        let minuteString = String(format: "%02d", minute)
        return String(format: "%02d:%@", hour, minuteString)
    }
}

struct DayScheduleStore {
    private let schedulesByDay: [Date: DaySchedule]

    init(schedulesByDay: [Date: DaySchedule]) {
        self.schedulesByDay = schedulesByDay
    }

    func schedule(for date: Date) -> DaySchedule {
        let day = Calendar.current.startOfDay(for: date)
        if let schedule = schedulesByDay[day] {
            return schedule
        }
        return DaySchedule(date: day, events: [])
    }

    static func empty() -> DayScheduleStore {
        DayScheduleStore(schedulesByDay: [:])
    }
}

@MainActor
final class LocalEventStore: ObservableObject {
    private let storageKey = "LocalEventStore.events.v1"
    private let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar.current
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    @Published private var eventsByDay: [Date: [DayEvent]] = [:] {
        didSet {
            persistEvents()
        }
    }

    init() {
        loadEvents()
    }

    func events(for date: Date) -> [DayEvent] {
        let day = Calendar.current.startOfDay(for: date)
        return (eventsByDay[day] ?? []).filter { !$0.isDeleted }
    }

    func storedEvents(for date: Date) -> [DayEvent] {
        let day = Calendar.current.startOfDay(for: date)
        return eventsByDay[day] ?? []
    }

    func localEventsForSync() -> [DayEvent] {
        eventsByDay.values.flatMap { $0 }.filter { $0.isLocal }
    }

    func mergeSyncedEvents(_ events: [DayEvent]) {
        guard !events.isEmpty else { return }
        let calendar = Calendar.current
        var updated = eventsByDay

        for event in events {
            for (dayKey, dayEvents) in updated {
                if dayEvents.contains(where: { $0.id == event.id }) {
                    updated[dayKey] = dayEvents.filter { $0.id != event.id }
                }
            }
            let day = calendar.startOfDay(for: event.date)
            var dayEvents = updated[day] ?? []
            if let index = dayEvents.firstIndex(where: { $0.id == event.id }) {
                if event.updatedAt >= dayEvents[index].updatedAt {
                    dayEvents[index] = event
                }
            } else {
                dayEvents.append(event)
            }
            updated[day] = dayEvents.sorted { $0.startMinutes < $1.startMinutes }
        }

        eventsByDay = updated
    }

    func replaceSyncedEvents(_ events: [DayEvent]) {
        let calendar = Calendar.current
        var updated: [Date: [DayEvent]] = [:]
        for event in events where !event.isDeleted {
            let day = calendar.startOfDay(for: event.date)
            var dayEvents = updated[day] ?? []
            dayEvents.append(event)
            updated[day] = dayEvents.sorted { $0.startMinutes < $1.startMinutes }
        }
        eventsByDay = updated
    }

    func addEvent(_ event: DayEvent, on date: Date) {
        let day = Calendar.current.startOfDay(for: date)
        var events = eventsByDay[day] ?? []
        let updated = DayEvent(
            id: event.id,
            date: event.date,
            startMinutes: event.startMinutes,
            durationMinutes: event.durationMinutes,
            category: event.category,
            title: event.title,
            detail: event.detail,
            location: event.location,
            calendarName: event.calendarName,
            repeatRule: event.repeatRule,
            color: event.color,
            externalEventIdentifier: event.externalEventIdentifier,
            seriesID: event.seriesID,
            isLocal: event.isLocal,
            updatedAt: Date(),
            isDeleted: event.isDeleted
        )
        events.append(updated)
        eventsByDay[day] = events.sorted { $0.startMinutes < $1.startMinutes }
    }

    func updateEvent(_ event: DayEvent, on date: Date) {
        let day = Calendar.current.startOfDay(for: date)
        guard var events = eventsByDay[day],
              let index = events.firstIndex(where: { $0.id == event.id }) else { return }
        events[index] = DayEvent(
            id: event.id,
            date: event.date,
            startMinutes: event.startMinutes,
            durationMinutes: event.durationMinutes,
            category: event.category,
            title: event.title,
            detail: event.detail,
            location: event.location,
            calendarName: event.calendarName,
            repeatRule: event.repeatRule,
            color: event.color,
            externalEventIdentifier: event.externalEventIdentifier,
            seriesID: event.seriesID,
            isLocal: event.isLocal,
            updatedAt: Date(),
            isDeleted: event.isDeleted
        )
        eventsByDay[day] = events.sorted { $0.startMinutes < $1.startMinutes }
    }

    func deleteEvent(_ event: DayEvent, on date: Date) {
        let day = Calendar.current.startOfDay(for: date)
        guard var events = eventsByDay[day],
              let index = events.firstIndex(where: { $0.id == event.id }) else { return }
        let existing = events[index]
        events[index] = DayEvent(
            id: existing.id,
            date: existing.date,
            startMinutes: existing.startMinutes,
            durationMinutes: existing.durationMinutes,
            category: existing.category,
            title: existing.title,
            detail: existing.detail,
            location: existing.location,
            calendarName: existing.calendarName,
            repeatRule: existing.repeatRule,
            color: existing.color,
            externalEventIdentifier: existing.externalEventIdentifier,
            seriesID: existing.seriesID,
            isLocal: existing.isLocal,
            updatedAt: Date(),
            isDeleted: true
        )
        eventsByDay[day] = events
    }

    func deleteSeries(_ seriesID: UUID, from date: Date) {
        let startDay = Calendar.current.startOfDay(for: date)
        for (day, events) in eventsByDay {
            guard day >= startDay else { continue }
            let updated = events.map { event -> DayEvent in
                guard event.seriesID == seriesID else { return event }
                return DayEvent(
                    id: event.id,
                    date: event.date,
                    startMinutes: event.startMinutes,
                    durationMinutes: event.durationMinutes,
                    category: event.category,
                    title: event.title,
                    detail: event.detail,
                    location: event.location,
                    calendarName: event.calendarName,
                    repeatRule: event.repeatRule,
                    color: event.color,
                    externalEventIdentifier: event.externalEventIdentifier,
                    seriesID: event.seriesID,
                    isLocal: event.isLocal,
                    updatedAt: Date(),
                    isDeleted: true
                )
            }
            eventsByDay[day] = updated
        }
    }

    func updateSeries(_ seriesID: UUID, from date: Date, with template: DayEvent) {
        let startDay = Calendar.current.startOfDay(for: date)
        for (day, events) in eventsByDay {
            guard day >= startDay else { continue }
            let updated = events.map { event -> DayEvent in
                guard event.seriesID == seriesID else { return event }
                return DayEvent(
                    id: event.id,
                    date: day,
                    startMinutes: template.startMinutes,
                    durationMinutes: template.durationMinutes,
                    category: template.category,
                    title: template.title,
                    detail: template.detail,
                    location: template.location,
                    calendarName: template.calendarName,
                    repeatRule: template.repeatRule,
                    color: template.color,
                    externalEventIdentifier: event.externalEventIdentifier ?? template.externalEventIdentifier,
                    seriesID: seriesID,
                    isLocal: true,
                    updatedAt: Date(),
                    isDeleted: false
                )
            }
            eventsByDay[day] = updated.sorted { $0.startMinutes < $1.startMinutes }
        }
    }

    func loadSampleEvents() {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        let nextWeek = calendar.date(byAdding: .day, value: 6, to: today) ?? today
        let twoWeeksOut = calendar.date(byAdding: .day, value: 13, to: today) ?? today
        let twoDaysOut = calendar.date(byAdding: .day, value: 2, to: today) ?? today
        let threeDaysOut = calendar.date(byAdding: .day, value: 3, to: today) ?? today

        eventsByDay = [:]

        addSampleEvent(
            on: today,
            startMinutes: 540,
            durationMinutes: 60,
            title: "Morning Run",
            category: "Health",
            color: .green,
            location: "Waterfront"
        )
        addSampleEvent(
            on: today,
            startMinutes: 615,
            durationMinutes: 45,
            title: "Design Sync",
            category: "Work",
            color: .blue,
            location: "Studio A"
        )
        addSampleEvent(
            on: today,
            startMinutes: 630,
            durationMinutes: 90,
            title: "Product Review",
            category: "Work",
            color: .purple,
            location: "Conference Room"
        )
        addSampleEvent(
            on: today,
            startMinutes: 780,
            durationMinutes: 30,
            title: "Coffee with Sam",
            category: "Personal",
            color: .orange,
            location: "River Cafe"
        )
        addSampleEvent(
            on: today,
            startMinutes: 900,
            durationMinutes: 120,
            title: "Deep Work Block",
            category: "Focus",
            color: .teal,
            location: "Home Office"
        )
        addSampleEvent(
            on: today,
            startMinutes: 1080,
            durationMinutes: 75,
            title: "Yoga Class",
            category: "Wellness",
            color: .pink,
            location: "Flow Studio"
        )
        addSampleEvent(
            on: today,
            startMinutes: 1140,
            durationMinutes: 90,
            title: "Sunset Walk",
            category: "Personal",
            color: .orange,
            location: "Harbor Path"
        )
        addSampleEvent(
            on: today,
            startMinutes: 1200,
            durationMinutes: 120,
            title: "Dinner with Friends",
            category: "Social",
            color: .red,
            location: "Noonlight Bistro"
        )
        addSampleEvent(
            on: today,
            startMinutes: 1320,
            durationMinutes: 60,
            title: "Reading Hour",
            category: "Personal",
            color: .teal,
            location: "Home"
        )

        addSampleEvent(
            on: tomorrow,
            startMinutes: 480,
            durationMinutes: 30,
            title: "Flight Check-in",
            category: "Travel",
            color: .yellow,
            location: "Online"
        )
        addSampleEvent(
            on: tomorrow,
            startMinutes: 600,
            durationMinutes: 120,
            title: "Client Workshop",
            category: "Work",
            color: .blue,
            location: "Downtown Hub"
        )
        addSampleEvent(
            on: tomorrow,
            startMinutes: 930,
            durationMinutes: 45,
            title: "Lunch with Maya",
            category: "Personal",
            color: .orange,
            location: "Market Square"
        )
        addSampleEvent(
            on: tomorrow,
            startMinutes: 1110,
            durationMinutes: 60,
            title: "Evening Run",
            category: "Health",
            color: .green,
            location: "City Loop"
        )
        addSampleEvent(
            on: tomorrow,
            startMinutes: 1230,
            durationMinutes: 90,
            title: "Film Night",
            category: "Personal",
            color: .purple,
            location: "Living Room"
        )

        addSampleEvent(
            on: yesterday,
            startMinutes: 540,
            durationMinutes: 45,
            title: "Strategy Review",
            category: "Work",
            color: .purple,
            location: "Room 3B"
        )
        addSampleEvent(
            on: yesterday,
            startMinutes: 720,
            durationMinutes: 60,
            title: "Creative Sprint",
            category: "Work",
            color: .blue,
            location: "Studio B"
        )
        addSampleEvent(
            on: yesterday,
            startMinutes: 1140,
            durationMinutes: 75,
            title: "Community Meetup",
            category: "Social",
            color: .orange,
            location: "Hall C"
        )

        addSampleEvent(
            on: nextWeek,
            startMinutes: 600,
            durationMinutes: 90,
            title: "Quarterly Planning",
            category: "Work",
            color: .blue,
            location: "HQ Boardroom"
        )
        addSampleEvent(
            on: nextWeek,
            startMinutes: 900,
            durationMinutes: 60,
            title: "Family Dinner",
            category: "Personal",
            color: .pink,
            location: "Home"
        )
        addSampleEvent(
            on: nextWeek,
            startMinutes: 1140,
            durationMinutes: 120,
            title: "Evening Workshop",
            category: "Work",
            color: .blue,
            location: "Innovation Lab"
        )

        addSampleEvent(
            on: twoDaysOut,
            startMinutes: 540,
            durationMinutes: 45,
            title: "Marketing Sync",
            category: "Work",
            color: .blue,
            location: "Room 5A"
        )
        addSampleEvent(
            on: twoDaysOut,
            startMinutes: 960,
            durationMinutes: 60,
            title: "Pilates Session",
            category: "Wellness",
            color: .pink,
            location: "Studio Loft"
        )
        addSampleEvent(
            on: twoDaysOut,
            startMinutes: 1140,
            durationMinutes: 90,
            title: "Dinner Reservation",
            category: "Personal",
            color: .orange,
            location: "Corner Table"
        )

        addSampleEvent(
            on: threeDaysOut,
            startMinutes: 510,
            durationMinutes: 60,
            title: "Morning Review",
            category: "Work",
            color: .purple,
            location: "HQ South"
        )
        addSampleEvent(
            on: threeDaysOut,
            startMinutes: 780,
            durationMinutes: 45,
            title: "Design Jam",
            category: "Work",
            color: .blue,
            location: "Studio C"
        )
        addSampleEvent(
            on: threeDaysOut,
            startMinutes: 1200,
            durationMinutes: 120,
            title: "Cookout Night",
            category: "Social",
            color: .red,
            location: "Rooftop"
        )

        addSampleEvent(
            on: twoWeeksOut,
            startMinutes: 660,
            durationMinutes: 180,
            title: "Offsite Retreat",
            category: "Team",
            color: .green,
            location: "Lakeside Lodge"
        )
    }

    private func addSampleEvent(
        on date: Date,
        startMinutes: Int,
        durationMinutes: Int,
        title: String,
        category: String,
        color: Color,
        location: String
    ) {
        let day = Calendar.current.startOfDay(for: date)
        let event = DayEvent(
            date: day,
            startMinutes: startMinutes,
            durationMinutes: durationMinutes,
            category: category,
            title: title,
            detail: nil,
            location: location,
            calendarName: category,
            repeatRule: nil,
            color: color,
            seriesID: nil,
            isLocal: true
        )
        addEvent(event, on: day)
    }

    private func persistEvents() {
        let keyed = eventsByDay.reduce(into: [String: [StoredEvent]]()) { result, entry in
            let key = dayFormatter.string(from: entry.key)
            result[key] = entry.value.map { StoredEvent(from: $0) }
        }
        do {
            let data = try JSONEncoder().encode(keyed)
            UserDefaults.standard.set(data, forKey: storageKey)
        } catch {
            assertionFailure("Failed to persist events: \(error)")
        }
    }

    private func loadEvents() {
        guard let data = UserDefaults.standard.data(forKey: storageKey) else { return }
        do {
            let keyed = try JSONDecoder().decode([String: [StoredEvent]].self, from: data)
            var restored: [Date: [DayEvent]] = [:]
            for (key, storedEvents) in keyed {
                if let day = dayFormatter.date(from: key) {
                    restored[Calendar.current.startOfDay(for: day)] = storedEvents.map { $0.toDayEvent() }
                }
            }
            eventsByDay = restored
        } catch {
            assertionFailure("Failed to load events: \(error)")
        }
    }

    func resetAllData() {
        eventsByDay = [:]
        UserDefaults.standard.removeObject(forKey: storageKey)
    }
}

private struct StoredEvent: Codable {
    let id: UUID
    let date: Date
    let startMinutes: Int
    let durationMinutes: Int
    let category: String
    let title: String
    let detail: String?
    let location: String?
    let calendarName: String?
    let repeatRule: String?
    let colorComponents: [CGFloat]
    let externalEventIdentifier: String?
    let seriesID: UUID?
    let isLocal: Bool
    let updatedAt: Date
    let isDeleted: Bool

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        date = try container.decode(Date.self, forKey: .date)
        startMinutes = try container.decode(Int.self, forKey: .startMinutes)
        durationMinutes = try container.decode(Int.self, forKey: .durationMinutes)
        category = try container.decode(String.self, forKey: .category)
        title = try container.decode(String.self, forKey: .title)
        detail = try container.decodeIfPresent(String.self, forKey: .detail)
        location = try container.decodeIfPresent(String.self, forKey: .location)
        calendarName = try container.decodeIfPresent(String.self, forKey: .calendarName)
        repeatRule = try container.decodeIfPresent(String.self, forKey: .repeatRule)
        colorComponents = try container.decode([CGFloat].self, forKey: .colorComponents)
        externalEventIdentifier = try container.decodeIfPresent(String.self, forKey: .externalEventIdentifier)
        seriesID = try container.decodeIfPresent(UUID.self, forKey: .seriesID)
        isLocal = try container.decode(Bool.self, forKey: .isLocal)
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? date
        isDeleted = try container.decodeIfPresent(Bool.self, forKey: .isDeleted) ?? false
    }

    init(from event: DayEvent) {
        id = event.id
        date = event.date
        startMinutes = event.startMinutes
        durationMinutes = event.durationMinutes
        category = event.category
        title = event.title
        detail = event.detail
        location = event.location
        calendarName = event.calendarName
        repeatRule = event.repeatRule
        colorComponents = event.color.rgbaComponents()
        externalEventIdentifier = event.externalEventIdentifier
        seriesID = event.seriesID
        isLocal = event.isLocal
        updatedAt = event.updatedAt
        isDeleted = event.isDeleted
    }

    func toDayEvent() -> DayEvent {
        DayEvent(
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
            color: Color.fromRGBA(colorComponents),
            externalEventIdentifier: externalEventIdentifier,
            seriesID: seriesID,
            isLocal: isLocal,
            updatedAt: updatedAt,
            isDeleted: isDeleted
        )
    }
}

private extension Color {
    func rgbaComponents() -> [CGFloat] {
        let uiColor = UIColor(self)
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        uiColor.getRed(&r, green: &g, blue: &b, alpha: &a)
        return [r, g, b, a]
    }

    static func fromRGBA(_ components: [CGFloat]) -> Color {
        let r = components.count > 0 ? components[0] : 0
        let g = components.count > 1 ? components[1] : 0
        let b = components.count > 2 ? components[2] : 0
        let a = components.count > 3 ? components[3] : 1
        return Color(.sRGB, red: Double(r), green: Double(g), blue: Double(b), opacity: Double(a))
    }
}
