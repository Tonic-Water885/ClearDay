import WidgetKit
import SwiftUI
import UIKit

struct ClearDayCalendarWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSharedStore.calendarWidgetKind, provider: CalendarProvider()) { entry in
            CalendarWidgetView(entry: entry)
        }
        .configurationDisplayName("Calendar")
        .description("See today’s schedule at a glance.")
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .systemLarge,
            .accessoryCircular,
            .accessoryRectangular,
            .accessoryInline
        ])
    }
}

struct CalendarEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetCalendarSnapshot?
}

struct CalendarProvider: TimelineProvider {
    func placeholder(in context: Context) -> CalendarEntry {
        let now = Date()
        let sample = WidgetCalendarSnapshot(
            date: now,
            events: [
                WidgetEvent(
                    id: UUID(),
                    title: "Standup",
                    startDate: now.addingTimeInterval(900),
                    endDate: now.addingTimeInterval(1800),
                    colorComponents: [0.2, 0.45, 0.9, 1],
                    location: "Studio",
                    calendarName: "Work"
                )
            ]
        )
        return CalendarEntry(date: now, snapshot: sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (CalendarEntry) -> Void) {
        completion(CalendarEntry(date: Date(), snapshot: WidgetSharedStore.readCalendarSnapshot()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CalendarEntry>) -> Void) {
        let entry = CalendarEntry(date: Date(), snapshot: WidgetSharedStore.readCalendarSnapshot())
        let nextRefresh = Date().addingTimeInterval(900)
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }
}

private struct CalendarWidgetView: View {
    let entry: CalendarEntry
    @Environment(\.widgetFamily) private var family

    private let addEventURL = URL(string: "clearday2://add-event")!

    var body: some View {
        switch family {
        case .accessoryCircular:
            accessoryCircular
        case .accessoryRectangular:
            accessoryRectangular
        case .accessoryInline:
            accessoryInline
        case .systemSmall:
            smallContent
        case .systemMedium:
            mediumContent
        default:
            largeContent
        }
    }

    private var smallContent: some View {
        baseContainer(padding: 12) {
            if let event = nextTodayEvent {
                EventDetailBlock(
                    event: event,
                    titleSize: 20,
                    timeSize: 13,
                    detailSize: 12,
                    showTimeRange: true,
                    showColorLine: false,
                    showCalendarName: false
                )
            } else {
                EmptyStateText(text: "No more events today")
            }
        }
        .widgetURL(URL(string: "clearday2://calendar"))
    }

    private var mediumContent: some View {
        baseContainer(padding: 12) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 12) {
                    if let event = nextTodayEvent {
                        EventDetailBlock(
                            event: event,
                            titleSize: 18,
                            timeSize: 12,
                            detailSize: 11,
                            showTimeRange: true,
                            showColorLine: false,
                            showCalendarName: true
                        )
                    } else {
                        EmptyStateText(text: "No more today")
                    }

                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 6)
                .layoutPriority(1)

                Divider()
                    .frame(width: 1)

                VStack(alignment: .leading, spacing: 10) {
                    Text(rightColumnTitle)
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)

                    ForEach(rightColumnEvents, id: \.id) { event in
                        HStack(spacing: 8) {
                            Image(systemName: "calendar")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(WidgetSharedStore.color(from: event.colorComponents))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(event.title)
                                    .font(.system(size: 13, weight: .medium, design: .rounded))
                                    .lineLimit(1)
                                Text(event.startDate, style: .time)
                                    .font(.system(size: 12, weight: .medium, design: .rounded))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    if rightColumnEvents.isEmpty {
                        Text("No upcoming events")
                            .font(.system(size: 13, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .layoutPriority(1)
            }
        }
        .widgetURL(URL(string: "clearday2://calendar"))
    }

    private var largeContent: some View {
        baseContainer(padding: 12) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                    Text(largeHeaderString.uppercased())
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.red)
                        .tracking(0.6)
                    Spacer()
                    Link(destination: addEventURL) {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(Color.blue)
                    }
                }

                if largeTodayEvents.isEmpty && largeTomorrowEvents.isEmpty {
                    EmptyStateText(text: "No upcoming events")
                } else {
                    if !largeTodayEvents.isEmpty {
                        ForEach(largeTodayEvents, id: \.id) { event in
                            LargeEventCard(event: event, showEndTime: true)
                        }
                    }

                    if !largeTomorrowEvents.isEmpty {
                        Text("Tomorrow".uppercased())
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundStyle(.secondary)
                            .tracking(0.6)
                            .padding(.top, 6)

                        ForEach(largeTomorrowEvents, id: \.id) { event in
                            LargeEventCard(event: event, showEndTime: true)
                        }
                    }
                }

                Spacer(minLength: 0)
            }
        }
        .widgetURL(URL(string: "clearday2://calendar"))
    }

    private func headerRow(title: String, subtitle: String) -> some View {
        HStack {
            HStack(spacing: 8) {
                Image(systemName: "calendar.badge.clock")
                    .foregroundStyle(Color.blue)
                Text(title)
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
            }
            Spacer()
            Text(subtitle)
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
        }
    }

    private func baseContainer<Content: View>(padding: CGFloat = 16, @ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(padding)
    }

    private var dayString: String {
        Date().formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    private var largeHeaderString: String {
        entry.date.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))
    }

    private var todayStart: Date {
        Calendar.current.startOfDay(for: entry.date)
    }

    private var tomorrowStart: Date {
        Calendar.current.date(byAdding: .day, value: 1, to: todayStart) ?? todayStart
    }

    private var todayEvents: [WidgetEvent] {
        eventsForDay(todayStart)
    }

    private var tomorrowEvents: [WidgetEvent] {
        eventsForDay(tomorrowStart)
    }

    private var largeTodayEvents: [WidgetEvent] {
        Array(todayEvents.prefix(4))
    }

    private var largeTomorrowEvents: [WidgetEvent] {
        let remaining = max(4 - largeTodayEvents.count, 0)
        guard remaining > 0 else { return [] }
        return Array(tomorrowEvents.prefix(remaining))
    }

    private func eventsForDay(_ day: Date) -> [WidgetEvent] {
        let now = Date()
        return sortedEvents.filter {
            Calendar.current.isDate($0.startDate, inSameDayAs: day) && $0.endDate > now
        }
    }

    private var upcomingEvents: [WidgetEvent] {
        let now = Date()
        return sortedEvents.filter { $0.endDate > now }
    }

    private var sortedEvents: [WidgetEvent] {
        events.sorted { $0.startDate < $1.startDate }
    }

    private var events: [WidgetEvent] {
        entry.snapshot?.events ?? []
    }

    private var nextEvent: WidgetEvent? {
        let now = Date()
        if let current = sortedEvents.first(where: { $0.startDate <= now && $0.endDate > now }) {
            return current
        }
        return sortedEvents.first(where: { $0.startDate > now })
    }

    private var nextTodayEvent: WidgetEvent? {
        todayEvents.sorted { $0.startDate < $1.startDate }.first
    }

    private var rightColumnTitle: String {
        if todayEvents.isEmpty && !tomorrowEvents.isEmpty {
            return "Tomorrow"
        }
        return "Later"
    }

    private var rightColumnEvents: [WidgetEvent] {
        if todayEvents.isEmpty && !tomorrowEvents.isEmpty {
            return Array(tomorrowEvents.prefix(3))
        }
        var list = upcomingEvents
        if let first = nextTodayEvent, let index = list.firstIndex(where: { $0.id == first.id }) {
            list.remove(at: index)
        }
        return Array(list.prefix(3))
    }

    private var accessoryCircular: some View {
        let count = upcomingEvents.count
        return ZStack {
            Circle().strokeBorder(Color.blue.opacity(0.25), lineWidth: 4)
            Text("\(count)")
                .font(.system(size: 18, weight: .bold, design: .rounded))
        }
    }

    private var accessoryRectangular: some View {
        let next = nextEvent
        return VStack(alignment: .leading, spacing: 4) {
            Text("Next")
                .font(.system(size: 13, weight: .semibold, design: .rounded))
            if let next {
                Text(next.title)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .lineLimit(1)
                Text(next.startDate, style: .time)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            } else {
                Text("No events")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var accessoryInline: some View {
        let count = upcomingEvents.count
        return Text("\(count) events left")
    }
}

private struct EventDetailBlock: View {
    let event: WidgetEvent
    let titleSize: CGFloat
    let timeSize: CGFloat
    let detailSize: CGFloat
    let showTimeRange: Bool
    let showColorLine: Bool
    let showCalendarName: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(event.title)
                .font(.system(size: titleSize, weight: .bold, design: .rounded))
                .foregroundStyle(.primary)
                .lineLimit(2)

            Text(timeStatus)
                .font(.system(size: timeSize, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)

            if showTimeRange {
                HStack(spacing: 8) {
                    Image(systemName: "clock")
                        .font(.system(size: detailSize, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text("\(event.startDate.formatted(date: .omitted, time: .shortened)) • \(event.endDate.formatted(date: .omitted, time: .shortened))")
                        .font(.system(size: detailSize, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }

            if let location, !location.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "mappin.and.ellipse")
                        .font(.system(size: detailSize, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text(location)
                        .font(.system(size: detailSize, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            if showCalendarName, let calendarName, !calendarName.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "calendar")
                        .font(.system(size: detailSize, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text(calendarName)
                        .font(.system(size: detailSize, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            if showColorLine {
                RoundedRectangle(cornerRadius: 3)
                    .fill(WidgetSharedStore.color(from: event.colorComponents))
                    .frame(height: 4)
            }
        }
    }

    private var location: String? {
        event.location
    }

    private var calendarName: String? {
        event.calendarName
    }

    private var timeStatus: String {
        let now = Date()
        if event.startDate <= now && event.endDate > now {
            let minutes = max(Int(event.endDate.timeIntervalSince(now) / 60), 1)
            return minutes == 1 ? "1 min left" : "\(minutes) mins left"
        }
        let minutes = max(Int(event.startDate.timeIntervalSince(now) / 60), 1)
        if minutes <= 60 {
            return minutes == 1 ? "In 1 min" : "In \(minutes) mins"
        }
        return "Starts at \(event.startDate.formatted(date: .omitted, time: .shortened))"
    }
}

private struct EventCard: View {
    let event: WidgetEvent
    let showTimeRange: Bool

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 4)
                .fill(WidgetSharedStore.color(from: event.colorComponents))
                .frame(width: 6)

            VStack(alignment: .leading, spacing: 4) {
                Text(event.title)
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                if showTimeRange {
                    Text("\(event.startDate.formatted(date: .omitted, time: .shortened)) • \(event.endDate.formatted(date: .omitted, time: .shortened))")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(Color(.secondarySystemBackground))
        )
    }
}

private struct LargeEventCard: View {
    let event: WidgetEvent
    let showEndTime: Bool

    var body: some View {
        let accent = WidgetSharedStore.color(from: event.colorComponents)

        return HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(accent)
                .frame(width: 4)

            VStack(alignment: .leading, spacing: 4) {
                Text(event.title)
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                if let location = event.location, !location.isEmpty {
                    HStack(spacing: 6) {
                        Image(systemName: "mappin.and.ellipse")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(accent)
                        Text(location)
                            .font(.system(size: 13, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 4) {
                Text(event.startDate, style: .time)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(accent)
                if showEndTime {
                    Text(event.endDate, style: .time)
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(.secondarySystemBackground))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [accent.opacity(0.25), accent.opacity(0.08)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                )
        )
    }
}

private struct MoreEventsRow: View {
    let count: Int

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(Color.red)
                .frame(width: 6, height: 6)
            Circle()
                .fill(Color.blue)
                .frame(width: 6, height: 6)
            Circle()
                .fill(Color.orange)
                .frame(width: 6, height: 6)

            Text("\(count) more events")
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}

private struct EventProgressBar: View {
    let event: WidgetEvent

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { _ in
            GeometryReader { proxy in
                let progress = progressValue
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.black.opacity(0.08))
                    Capsule()
                        .fill(WidgetSharedStore.color(from: event.colorComponents))
                        .frame(width: proxy.size.width * progress)
                }
            }
        }
        .frame(height: 6)
        .clipShape(Capsule())
    }

    private var progressValue: CGFloat {
        let now = Date()
        let duration = max(event.endDate.timeIntervalSince(event.startDate), 1)
        let elapsed = now.timeIntervalSince(event.startDate)
        let value = max(min(elapsed / duration, 1), 0)
        return CGFloat(value)
    }
}

private struct EmptyStateCard: View {
    let text: String

    var body: some View {
        HStack(spacing: 10) {
            Text(text)
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 60)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(Color(.secondarySystemBackground))
        )
    }
}

private struct EmptyStateText: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 15, weight: .semibold, design: .rounded))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 6)
    }
}

private struct TimelinePanel: View {
    let events: [WidgetEvent]

    var body: some View {
        VStack(spacing: 12) {
            ForEach(hourSlots, id: \.hour) { slot in
                HStack(alignment: .top, spacing: 12) {
                    Text(slot.label)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .frame(width: 44, alignment: .leading)

                    if let event = slot.event {
                        TimelineEventCard(event: event)
                    } else {
                        Rectangle()
                            .fill(Color(.separator))
                            .frame(height: 1)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 12)
                    }
                }
            }
        }
    }

    private var hourSlots: [HourSlot] {
        let calendar = Calendar.current
        let now = Date()
        let startHour = calendar.component(.hour, from: now)
        let day = calendar.startOfDay(for: now)

        return (0..<7).map { offset in
            let hour = (startHour + offset) % 24
            let label = String(format: "%02d:00", hour)
            var components = calendar.dateComponents([.year, .month, .day], from: day)
            components.hour = hour
            components.minute = 0
            let hourStart = calendar.date(from: components) ?? day

            let event = events.first { event in
                let sameDay = calendar.isDate(event.startDate, inSameDayAs: day)
                return sameDay && event.startDate <= hourStart && event.endDate > hourStart
            }
            return HourSlot(hour: hour, label: label, event: event)
        }
    }

    private struct HourSlot {
        let hour: Int
        let label: String
        let event: WidgetEvent?
    }
}

private struct TimelineEventCard: View {
    let event: WidgetEvent

    var body: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2)
                .fill(WidgetSharedStore.color(from: event.colorComponents))
                .frame(width: 4)

            VStack(alignment: .leading, spacing: 4) {
                Text(event.title)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Text("\(event.startDate.formatted(date: .omitted, time: .shortened)) • \(event.endDate.formatted(date: .omitted, time: .shortened))")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color(.secondarySystemBackground))
        )
    }
}
