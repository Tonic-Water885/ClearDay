import SwiftUI
import EventKit
import Combine
import UIKit

struct CalendarOption: Identifiable, Equatable {
    let id: String
    let title: String
    let color: Color
}

struct CalendarColorComponents: Codable, Equatable {
    let red: Double
    let green: Double
    let blue: Double
    let alpha: Double
}

struct CustomCalendar: Identifiable, Codable, Equatable {
    let id: String
    let title: String
    let color: CalendarColorComponents
}

@MainActor
final class CalendarEventStore: ObservableObject {
    private let eventStore = EKEventStore()
    private let fetchQueue = DispatchQueue(label: "CalendarEventStore.fetch", qos: .userInitiated)
    private var accessGranted = false
    private var integrationEnabled = true
    @Published private var cachedEvents: [Date: [DayEvent]] = [:]
    @Published private(set) var calendarNames: [String] = []
    @Published private(set) var calendarOptions: [CalendarOption] = []
    @Published var selectedCalendarIDs: Set<String> = [] {
        didSet {
            guard !isUpdatingSelection else { return }
            cachedEvents.removeAll()
            persistSelectedCalendars()
            refreshRequestedDays()
        }
    }
    private var requestedDays: Set<Date> = []
    private var pendingFetchDays: Set<Date> = []
    private var changeObserver: AnyCancellable?
    private var isUpdatingSelection = false

    private let selectedCalendarsKey = "CalendarEventStore.selectedCalendars.v1"
    private let customCalendarsKey = "CalendarEventStore.customCalendars.v1"
    private let localEventMapKey = "CalendarEventStore.localEventMap.v1"
    @Published private var customCalendars: [CustomCalendar] = []
    private var localEventMap: [UUID: String] = [:]

    init() {
        loadSelectedCalendars()
        loadCustomCalendars()
        loadLocalEventMap()
        changeObserver = NotificationCenter.default.publisher(for: .EKEventStoreChanged)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.refreshRequestedDays()
            }
    }

    func requestAccessIfNeeded() async {
        guard integrationEnabled else { return }
        guard !accessGranted else { return }
        do {
            if #available(iOS 17.0, *) {
                accessGranted = try await eventStore.requestFullAccessToEvents()
            } else {
                accessGranted = try await eventStore.requestAccess(to: .event)
            }
        } catch {
            accessGranted = false
        }

        if accessGranted {
            refreshCalendarOptions()
            refreshRequestedDays()
        }
    }

    func loadEvents(for date: Date, force: Bool) {
        let day = Calendar.current.startOfDay(for: date)
        requestedDays.insert(day)
        guard integrationEnabled else {
            cachedEvents[day] = []
            return
        }
        guard accessGranted, force || cachedEvents[day] == nil else { return }
        if pendingFetchDays.contains(day) { return }

        if selectedCalendarIDs.isEmpty {
            cachedEvents[day] = []
            return
        }

        pendingFetchDays.insert(day)

        let start = day
        let end = Calendar.current.date(byAdding: .day, value: 1, to: day) ?? day
        let selectedIDs = selectedCalendarIDs

        fetchQueue.async { [weak self] in
            guard let self else { return }
            let store = EKEventStore()
            let calendars = store.calendars(for: .event)
                .filter { selectedIDs.contains($0.calendarIdentifier) }
            let predicate = store.predicateForEvents(withStart: start, end: end, calendars: calendars)
            let events = store.events(matching: predicate)

            let mapped: [DayEvent] = events.map { event in
                DayEvent(
                    date: day,
                    startMinutes: Calendar.current.component(.hour, from: event.startDate) * 60
                        + Calendar.current.component(.minute, from: event.startDate),
                    durationMinutes: max(Int(event.endDate.timeIntervalSince(event.startDate) / 60), 0),
                    category: event.calendar.title,
                    title: event.title ?? "Untitled",
                    detail: event.notes,
                    location: event.location,
                    calendarName: event.calendar.title,
                    repeatRule: event.recurrenceRules?.first?.description,
                    color: Color(event.calendar.cgColor),
                    externalEventIdentifier: event.eventIdentifier
                )
            }

            let sorted = mapped.sorted { $0.startMinutes < $1.startMinutes }
            DispatchQueue.main.async {
                self.cachedEvents[day] = sorted
                self.pendingFetchDays.remove(day)
                if self.accessGranted, self.calendarNames.isEmpty {
                    self.refreshCalendarOptions()
                }
            }
        }
    }

    func events(for date: Date) -> [DayEvent] {
        guard integrationEnabled else { return [] }
        let day = Calendar.current.startOfDay(for: date)
        return cachedEvents[day] ?? []
    }

    func historicalEvents(around date: Date, limit: Int = 120) async -> [DayEvent] {
        guard integrationEnabled, accessGranted else { return [] }

        let calendar = Calendar.current
        let monthStartComponents = calendar.dateComponents([.year, .month], from: calendar.startOfDay(for: date))
        let end = calendar.date(from: monthStartComponents) ?? date
        let start = calendar.date(byAdding: .month, value: -1, to: end) ?? date
        let selectedIDs = selectedCalendarIDs

        return await withCheckedContinuation { continuation in
            fetchQueue.async {
                let store = EKEventStore()
                let calendars = store.calendars(for: .event).filter {
                    selectedIDs.isEmpty || selectedIDs.contains($0.calendarIdentifier)
                }
                let predicate = store.predicateForEvents(withStart: start, end: end, calendars: calendars)
                let events = store.events(matching: predicate)
                    .filter { !($0.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                    .sorted { $0.startDate > $1.startDate }
                    .prefix(limit)

                let mapped = events.map { event in
                    let day = calendar.startOfDay(for: event.startDate)
                    return DayEvent(
                        date: day,
                        startMinutes: calendar.component(.hour, from: event.startDate) * 60
                            + calendar.component(.minute, from: event.startDate),
                        durationMinutes: max(Int(event.endDate.timeIntervalSince(event.startDate) / 60), 0),
                        category: event.calendar.title,
                        title: event.title ?? "Untitled",
                        detail: event.notes,
                        location: event.location,
                        calendarName: event.calendar.title,
                        repeatRule: event.recurrenceRules?.first?.description,
                        color: Color(event.calendar.cgColor),
                        externalEventIdentifier: event.eventIdentifier
                    )
                }

                continuation.resume(returning: mapped)
            }
        }
    }

    func setSelectedCalendar(_ id: String, isOn: Bool) {
        if isOn {
            selectedCalendarIDs.insert(id)
        } else {
            selectedCalendarIDs.remove(id)
        }
    }

    func setIntegrationEnabled(_ enabled: Bool) {
        integrationEnabled = enabled
        if enabled {
            refreshRequestedDays()
        } else {
            cachedEvents = [:]
            pendingFetchDays = []
        }
    }

    func addCustomCalendar(name: String, color: Color) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let resolvedName = uniqueCalendarName(from: trimmed)
        let newCalendar = CustomCalendar(
            id: "custom-\(UUID().uuidString)",
            title: resolvedName,
            color: colorComponents(from: color)
        )
        customCalendars.append(newCalendar)
        persistCustomCalendars()
        refreshCalendarOptions()
        return resolvedName
    }

    func deleteCustomCalendar(id: String) {
        customCalendars.removeAll { $0.id == id }
        persistCustomCalendars()
        refreshCalendarOptions()
    }

    var customCalendarOptions: [CalendarOption] {
        customCalendars.map {
            CalendarOption(id: $0.id, title: $0.title, color: color(from: $0.color))
        }
    }

    func syncLocalEventToAppleCalendar(_ event: DayEvent) async {
        guard integrationEnabled else { return }
        await requestAccessIfNeeded()
        guard accessGranted else { return }
        if event.isDeleted {
            deleteLocalEventFromAppleCalendar(event)
            return
        }

        let existingIdentifier = localEventMap[event.id]
        let ekEvent = existingIdentifier.flatMap { eventStore.event(withIdentifier: $0) } ?? EKEvent(eventStore: eventStore)
        ekEvent.title = event.title
        ekEvent.startDate = event.startDate(on: event.date)
        ekEvent.endDate = event.endDate(on: event.date)
        ekEvent.location = event.location
        ekEvent.notes = event.detail
        ekEvent.isAllDay = event.durationMinutes >= 24 * 60
        ekEvent.calendar = resolveCalendar(named: event.calendarName)
        do {
            try eventStore.save(ekEvent, span: .thisEvent, commit: true)
            if let identifier = ekEvent.eventIdentifier {
                localEventMap[event.id] = identifier
                persistLocalEventMap()
            }
        } catch {
            return
        }
    }

    func syncLocalEventsToAppleCalendar(_ events: [DayEvent]) async {
        guard integrationEnabled else { return }
        for event in events {
            await syncLocalEventToAppleCalendar(event)
        }
    }

    func deleteLocalEventFromAppleCalendar(_ event: DayEvent) {
        guard integrationEnabled else { return }
        if let identifier = localEventMap[event.id],
           let ekEvent = eventStore.event(withIdentifier: identifier) {
            do {
                try eventStore.remove(ekEvent, span: .thisEvent, commit: true)
            } catch {
                return
            }
        }
        localEventMap.removeValue(forKey: event.id)
        persistLocalEventMap()
    }

    func updateAppleCalendarEvent(
        _ event: DayEvent,
        title: String,
        startDate: Date,
        endDate: Date,
        location: String,
        notes: String,
        calendarName: String,
        isAllDay: Bool
    ) {
        guard integrationEnabled else { return }
        guard let identifier = event.externalEventIdentifier,
              let ekEvent = eventStore.event(withIdentifier: identifier) else { return }

        ekEvent.title = title
        ekEvent.startDate = startDate
        ekEvent.endDate = endDate
        ekEvent.location = location.isEmpty ? nil : location
        ekEvent.notes = notes.isEmpty ? nil : notes
        ekEvent.calendar = resolveCalendar(named: calendarName)
        ekEvent.isAllDay = isAllDay

        do {
            try eventStore.save(ekEvent, span: .thisEvent, commit: true)
            refreshRequestedDays()
        } catch {
            return
        }
    }

    func deleteAppleCalendarEvent(_ event: DayEvent) {
        guard integrationEnabled else { return }
        guard let identifier = event.externalEventIdentifier,
              let ekEvent = eventStore.event(withIdentifier: identifier) else { return }

        do {
            try eventStore.remove(ekEvent, span: .thisEvent, commit: true)
            refreshRequestedDays()
        } catch {
            return
        }
    }

    func resetAllData() async {
        await requestAccessIfNeeded()

        for identifier in localEventMap.values {
            guard let ekEvent = eventStore.event(withIdentifier: identifier) else { continue }
            do {
                try eventStore.remove(ekEvent, span: .thisEvent, commit: true)
            } catch {
                continue
            }
        }

        cachedEvents = [:]
        requestedDays = []
        pendingFetchDays = []
        localEventMap = [:]
        customCalendars = []
        isUpdatingSelection = true
        selectedCalendarIDs = []
        isUpdatingSelection = false
        calendarOptions = []
        calendarNames = []

        UserDefaults.standard.removeObject(forKey: selectedCalendarsKey)
        UserDefaults.standard.removeObject(forKey: customCalendarsKey)
        UserDefaults.standard.removeObject(forKey: localEventMapKey)
    }

    private func refreshRequestedDays() {
        guard integrationEnabled, accessGranted else { return }
        refreshCalendarOptions()
        for day in requestedDays {
            loadEvents(for: day, force: true)
        }
    }

    private func refreshCalendarOptions() {
        guard integrationEnabled else {
            calendarOptions = customCalendarOptions
            calendarNames = customCalendarOptions.map(\.title)
            return
        }
        let calendars = eventStore.calendars(for: .event)
        let eventKitOptions = calendars.map {
            CalendarOption(id: $0.calendarIdentifier, title: $0.title, color: Color($0.cgColor))
        }
        let customOptions = customCalendars.map {
            CalendarOption(id: $0.id, title: $0.title, color: color(from: $0.color))
        }
        calendarOptions = (eventKitOptions + customOptions).sorted { $0.title < $1.title }
        calendarNames = calendarOptions.map(\.title)
        isUpdatingSelection = true
        let available = Set(eventKitOptions.map(\.id))
        if selectedCalendarIDs.isEmpty {
            selectedCalendarIDs = available
            persistSelectedCalendars()
        } else {
            selectedCalendarIDs = selectedCalendarIDs.intersection(available)
        }
        isUpdatingSelection = false
    }

    private func selectedCalendarsForFetch() -> [EKCalendar]? {
        let calendars = eventStore.calendars(for: .event)
        if selectedCalendarIDs.isEmpty {
            return []
        }
        return calendars.filter { selectedCalendarIDs.contains($0.calendarIdentifier) }
    }

    private func persistSelectedCalendars() {
        let ids = Array(selectedCalendarIDs)
        UserDefaults.standard.set(ids, forKey: selectedCalendarsKey)
    }

    private func loadSelectedCalendars() {
        if let ids = UserDefaults.standard.array(forKey: selectedCalendarsKey) as? [String] {
            selectedCalendarIDs = Set(ids)
        }
    }

    private func persistCustomCalendars() {
        guard let data = try? JSONEncoder().encode(customCalendars) else { return }
        UserDefaults.standard.set(data, forKey: customCalendarsKey)
    }

    private func loadCustomCalendars() {
        guard let data = UserDefaults.standard.data(forKey: customCalendarsKey),
              let decoded = try? JSONDecoder().decode([CustomCalendar].self, from: data) else {
            customCalendars = []
            return
        }
        customCalendars = decoded
    }

    private func persistLocalEventMap() {
        let raw = Dictionary(uniqueKeysWithValues: localEventMap.map { ($0.key.uuidString, $0.value) })
        guard let data = try? JSONEncoder().encode(raw) else { return }
        UserDefaults.standard.set(data, forKey: localEventMapKey)
    }

    private func loadLocalEventMap() {
        guard let data = UserDefaults.standard.data(forKey: localEventMapKey),
              let decoded = try? JSONDecoder().decode([String: String].self, from: data) else {
            localEventMap = [:]
            return
        }
        localEventMap = Dictionary(uniqueKeysWithValues: decoded.compactMap { key, value in
            guard let id = UUID(uuidString: key) else { return nil }
            return (id, value)
        })
    }

    private func resolveCalendar(named name: String?) -> EKCalendar? {
        let calendars = eventStore.calendars(for: .event)
        if let name, let match = calendars.first(where: { $0.title == name }) {
            return match
        }
        return eventStore.defaultCalendarForNewEvents
    }

    private func uniqueCalendarName(from proposed: String) -> String {
        let existingTitles = Set(calendarOptions.map { $0.title.lowercased() })
        guard existingTitles.contains(proposed.lowercased()) else { return proposed }

        var suffix = 1
        while true {
            let candidate = "\(proposed) \(suffix)"
            if !existingTitles.contains(candidate.lowercased()) {
                return candidate
            }
            suffix += 1
        }
    }

    private func colorComponents(from color: Color) -> CalendarColorComponents {
        let uiColor = UIColor(color)
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        uiColor.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return CalendarColorComponents(
            red: Double(red),
            green: Double(green),
            blue: Double(blue),
            alpha: Double(alpha)
        )
    }

    private func color(from components: CalendarColorComponents) -> Color {
        Color(.sRGB, red: components.red, green: components.green, blue: components.blue, opacity: components.alpha)
    }
}
