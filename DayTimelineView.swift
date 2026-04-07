import SwiftUI

struct DayTimelineView: View {
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(AppIconModel.storageKey) private var selectedAppIconRawValue = AppIcon.primary.rawValue

    let date: Date
    let schedule: DaySchedule
    @Binding var preservedHour: Int
    let isSelected: Bool
    @Binding var sharedScrollPosition: ScrollPosition
    @Binding var sharedScrollOffset: CGFloat?
    @Binding var recenterTrigger: Int
    let onAppearLoad: () -> Void
    let onEventTap: (DayEvent) -> Void
    let onRequestToday: () -> Void
    let onAddEvent: (Date) -> Void

    @State private var didScrollToNow = false
    @State private var canCaptureOffset = false
    @State private var lastKnownHour: Int = Calendar.current.component(.hour, from: Date())
    @State private var viewportHeight: CGFloat = 0
    @State private var pendingRecenter = false
    @State private var hourOffsets: [Int: CGFloat] = [:]
    @State private var currentContentOffset: CGFloat = 0

    private let fallbackHourHeight: CGFloat = 120

    var body: some View {
        let theme = Theme(
            colorScheme: colorScheme,
            palette: AppIcon.current(from: selectedAppIconRawValue).themePalette
        )
        let currentEventID = currentEvent?.id
        let nextEventID = nextEvent?.id
        ZStack {
            LinearGradient(
                colors: [
                    theme.backgroundTop,
                    theme.backgroundBottom
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    GlassEffectContainer(spacing: 12) {
                        VStack(spacing: 12) {
                            if !allDayEvents.isEmpty {
                                TimeSectionHeader(title: "All day", systemImage: "calendar.badge.clock", theme: theme)
                                AllDayTimelineSection(events: allDayEvents, theme: theme, onEventTap: onEventTap)
                            }

                            if timedEvents.isEmpty {
                                TimeSectionHeader(title: "Morning", systemImage: "sunrise.fill", theme: theme)
                                TimelineSectionNoPlansCard(
                                    title: "Nothing planned",
                                    subtitle: "Nothing planned this morning.",
                                    theme: theme,
                                    onAdd: { onAddEvent(presetDate(for: date, hour: 6)) }
                                )
                                TimeSectionHeader(title: "Afternoon", systemImage: "sun.max.fill", theme: theme)
                                TimelineSectionNoPlansCard(
                                    title: "Nothing planned",
                                    subtitle: "Nothing planned this afternoon.",
                                    theme: theme,
                                    onAdd: { onAddEvent(presetDate(for: date, hour: 12)) }
                                )
                                TimeSectionHeader(title: "Evening", systemImage: "moon.stars.fill", theme: theme)
                                TimelineSectionNoPlansCard(
                                    title: "Nothing planned",
                                    subtitle: "Nothing planned this evening.",
                                    theme: theme,
                                    onAdd: { onAddEvent(presetDate(for: date, hour: 18)) }
                                )
                            } else {
                                ForEach(CalendarHour.all, id: \.id) { hour in
                                    let hourEvents = displayEventsForHour(hour.hour)
                                    let section = sectionForHour(hour.hour)

                                    if hour.hour == 0, let section, !sectionIsEmpty(section) {
                                        TimeSectionHeader(title: "Early", systemImage: "moon.zzz.fill", theme: theme)
                                    }
                                    if hour.hour == 6 {
                                        TimeSectionHeader(title: "Morning", systemImage: "sunrise.fill", theme: theme)
                                    }
                                    if hour.hour == 12 {
                                        TimeSectionHeader(title: "Afternoon", systemImage: "sun.max.fill", theme: theme)
                                    }
                                    if hour.hour == 18 {
                                        TimeSectionHeader(title: "Evening", systemImage: "moon.stars.fill", theme: theme)
                                    }

                                    if let section, section.startHour == 0, sectionIsEmpty(section) {
                                        EmptyView()
                                            .id(hour.hour)
                                    } else if let section, sectionIsEmpty(section), section.startHour != 0 {
                                        if section.startHour == hour.hour {
                                            TimelineSectionNoPlansCard(
                                                title: "Nothing planned",
                                                subtitle: section.subtitle,
                                                theme: theme,
                                                onAdd: { onAddEvent(presetDate(for: date, hour: section.presetHour)) }
                                            )
                                            .id(hour.hour)
                                        }
                                    } else if hourIsCoveredWithoutStartingEvent(hour.hour) {
                                        EmptyView()
                                            .id(hour.hour)
                                    } else {
                                        TimelineHourBlock(
                                            hour: hour,
                                            events: hourEvents,
                                            allTimedEvents: timedEvents,
                                            currentEventID: currentEventID,
                                            nextEventID: nextEventID,
                                            theme: theme,
                                            isPastEvent: isPastEvent,
                                            date: date,
                                            onEventTap: onEventTap
                                        )
                                        .id(hour.hour)
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 116)
                        .padding(.bottom, 120)
                    }
                }
                .coordinateSpace(name: "timeline")
                .contentShape(Rectangle())
                .scrollPosition($sharedScrollPosition)
                .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentOffset.y }) { _, newValue in
                    guard isSelected else { return }
                    currentContentOffset = newValue
                    if canCaptureOffset {
                        sharedScrollOffset = newValue
                    }
                }
                .onScrollGeometryChange(for: CGFloat.self, of: { $0.visibleRect.height }) { _, newValue in
                    if newValue > 0 {
                        viewportHeight = newValue
                        if pendingRecenter {
                            recenterToQuarter(animated: true)
                            pendingRecenter = false
                        } else {
                            tryScrollToNowIfNeeded()
                        }
                    }
                }
                .onPreferenceChange(HourOffsetPreferenceKey.self) { values in
                    hourOffsets = values
                    guard canCaptureOffset,
                          let nearest = values.min(by: { abs($0.value) < abs($1.value) }) else { return }
                    lastKnownHour = nearest.key
                    if preservedHour != nearest.key {
                        preservedHour = nearest.key
                    }
                }
                .onAppear {
                    onAppearLoad()
                    if isSelected {
                        didScrollToNow = false
                        if isToday {
                            sharedScrollOffset = nil
                        }
                        applySharedScrollOffsetIfNeeded()
                        tryScrollToNowIfNeeded()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                            canCaptureOffset = true
                        }
                    }
                }
                .onChange(of: isSelected) { _, newValue in
                    if newValue {
                        didScrollToNow = false
                        if isToday {
                            sharedScrollOffset = nil
                        }
                        applySharedScrollOffsetIfNeeded()
                        tryScrollToNowIfNeeded()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                            canCaptureOffset = true
                        }
                    } else {
                        canCaptureOffset = false
                    }
                }
                .onChange(of: recenterTrigger) { _, _ in
                    guard isSelected else { return }
                    pendingRecenter = viewportHeight <= 0
                    if !pendingRecenter {
                        recenterToQuarter(animated: true)
                    }
                }
            }
        }
        .ignoresSafeArea()
        .simultaneousGesture(
            TapGesture(count: 2).onEnded {
                if isToday {
                    recenterToQuarter()
                } else {
                    onRequestToday()
                }
            }
        )
        .onDisappear {
            preservedHour = lastKnownHour
        }
    }

    private var isToday: Bool {
        Calendar.current.isDateInToday(date)
    }

    private func applySharedScrollOffsetIfNeeded() {
        guard let offset = sharedScrollOffset else { return }
        DispatchQueue.main.async {
            sharedScrollPosition.scrollTo(y: offset)
            currentContentOffset = offset
        }
    }

    private func tryScrollToNowIfNeeded() {
        guard isSelected,
              isToday,
              sharedScrollOffset == nil,
              !didScrollToNow,
              viewportHeight > 0 else { return }
        didScrollToNow = true
        if let targetOffset = currentTimeTargetOffset() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                sharedScrollPosition.scrollTo(y: targetOffset)
                sharedScrollOffset = targetOffset
            }
        }
    }

    private func recenterToQuarter(animated: Bool = true) {
        if let targetOffset = currentTimeTargetOffset() {
            if animated {
                withAnimation(.easeOut(duration: 0.45)) {
                    sharedScrollPosition.scrollTo(y: targetOffset)
                }
            } else {
                sharedScrollPosition.scrollTo(y: targetOffset)
            }
            sharedScrollOffset = targetOffset
        }
    }

    private func currentTimeTargetOffset() -> CGFloat? {
        let calendar = Calendar.current
        let hour = calendar.component(.hour, from: Date())
        let minute = calendar.component(.minute, from: Date())

        guard let hourTop = hourOffsets[hour] else {
            let fallbackMinutes = hour * 60 + minute
            let yOffset = CGFloat(fallbackMinutes) / 60.0 * fallbackHourHeight
            return max(yOffset - viewportHeight * 0.25, 0)
        }

        let minuteOffset = CGFloat(minute) / 60.0 * fallbackHourHeight
        let yOffset = (hourTop + currentContentOffset) + minuteOffset
        return max(yOffset - viewportHeight * 0.25, 0)
    }

    private func eventsForHour(_ hour: Int) -> [DayEvent] {
        schedule.events
            .filter { $0.startHour == hour }
            .sorted {
                if $0.startMinute == $1.startMinute {
                    return $0.title < $1.title
                }
                return $0.startMinute < $1.startMinute
            }
    }

    private func displayEventsForHour(_ hour: Int) -> [DayEvent] {
        timedEvents
            .filter { anchorHour(for: $0) == hour }
            .sorted {
                if $0.startMinutes == $1.startMinutes {
                    return $0.title < $1.title
                }
                return $0.startMinutes < $1.startMinutes
            }
    }

    private func hourIsCoveredWithoutStartingEvent(_ hour: Int) -> Bool {
        guard displayEventsForHour(hour).isEmpty else { return false }
        let minuteMark = hour * 60
        return timedEvents.contains { event in
            let eventEnd = event.startMinutes + max(event.durationMinutes, 0)
            return event.startMinutes < minuteMark && eventEnd > minuteMark
        }
    }

    private func anchorHour(for event: DayEvent) -> Int {
        let orderedEvents = timedEvents.sorted {
            if $0.startMinutes == $1.startMinutes {
                return $0.title < $1.title
            }
            return $0.startMinutes < $1.startMinutes
        }

        var clusterAnchorHour = event.startHour
        var clusterEnd = event.startMinutes + max(event.durationMinutes, 0)

        for candidate in orderedEvents {
            guard candidate.startMinutes <= event.startMinutes else { break }

            let candidateEnd = candidate.startMinutes + max(candidate.durationMinutes, 0)

            if candidate.id == event.id {
                return clusterAnchorHour
            }

            if candidate.startMinutes < clusterEnd && candidateEnd > event.startMinutes {
                clusterAnchorHour = min(clusterAnchorHour, candidate.startHour)
                clusterEnd = max(clusterEnd, candidateEnd)
            } else if candidateEnd <= event.startMinutes {
                clusterAnchorHour = event.startHour
                clusterEnd = event.startMinutes + max(event.durationMinutes, 0)
            }
        }

        return clusterAnchorHour
    }


    private var sortedEvents: [DayEvent] {
        schedule.events.sorted { $0.startDate(on: date) < $1.startDate(on: date) }
    }

    private var currentEvent: DayEvent? {
        guard isToday else { return nil }
        return sortedEvents.first(where: { $0.isCurrent(on: date) })
    }

    private var nextEvent: DayEvent? {
        let now = Date()
        if isToday {
            return sortedEvents.first(where: { $0.startDate(on: date) > now })
        }
        return nil
    }

    private func isPastEvent(_ event: DayEvent) -> Bool {
        let calendar = Calendar.current
        let startOfDay = calendar.startOfDay(for: date)
        let startOfToday = calendar.startOfDay(for: Date())

        if startOfDay < startOfToday {
            return true
        }
        if startOfDay > startOfToday {
            return false
        }
        return event.isPast(on: date)
    }

    private func isAllDayEvent(_ event: DayEvent) -> Bool {
        if event.durationMinutes >= 24 * 60 { return true }
        if event.startMinutes == 0 && event.durationMinutes >= 23 * 60 { return true }
        return false
    }

    private var timedEvents: [DayEvent] {
        schedule.events.filter { !isAllDayEvent($0) }
    }

    private var allDayEvents: [DayEvent] {
        schedule.events.filter(isAllDayEvent)
    }


    private struct DaySection {
        let title: String
        let startHour: Int
        let endHour: Int
        let presetHour: Int
        let subtitle: String
    }

    private func sectionForHour(_ hour: Int) -> DaySection? {
        switch hour {
        case 0..<6:
            return DaySection(title: "Early", startHour: 0, endHour: 5, presetHour: 1, subtitle: "Nothing planned before morning.")
        case 6..<12:
            return DaySection(title: "Morning", startHour: 6, endHour: 11, presetHour: 6, subtitle: "Nothing planned this morning.")
        case 12..<18:
            return DaySection(title: "Afternoon", startHour: 12, endHour: 17, presetHour: 12, subtitle: "Nothing planned this afternoon.")
        case 18..<24:
            return DaySection(title: "Evening", startHour: 18, endHour: 23, presetHour: 18, subtitle: "Nothing planned this evening.")
        default:
            return nil
        }
    }

    private func sectionIsEmpty(_ section: DaySection) -> Bool {
        timedEvents.first(where: { section.startHour...section.endHour ~= $0.startHour }) == nil
    }


    private func presetDate(for day: Date, hour: Int) -> Date {
        let calendar = Calendar.current
        let base = calendar.startOfDay(for: day)
        return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: base) ?? base
    }

}

struct PillInfo {
    let title: String
    let subtitle: String
    let compactText: String
}


struct BottomControlBar: View {
    @Environment(\.colorScheme) private var colorScheme

    @State private var isLeftPressed = false
    @State private var didTriggerLeftLongPress = false
    @State private var leftLongPressTask: DispatchWorkItem?

    let style: BottomBarStyleSelection
    let pillInfo: PillInfo
    let leftSystemImage: String
    let onLeftTap: () -> Void
    let onLeftLongPress: () -> Void
    let leftEnabled: Bool
    let rightSystemImage: String
    let onRightTap: () -> Void
    let onPillTap: () -> Void
    let rightPresets: [Int]?
    let onPresetSelect: (Int) -> Void
    let rightGlassID: String?
    let glassNamespace: Namespace.ID?

    private var isCompact: Bool { style == .compact }
    private var controlHeight: CGFloat { isCompact ? 66 : 88 }
    private var circleSize: CGFloat { isCompact ? 54 : 72 }
    private var circleCornerRadius: CGFloat { isCompact ? 27 : 36 }
    private var circleIconSize: CGFloat { isCompact ? 21 : 24 }
    private var barSpacing: CGFloat { isCompact ? 6 : 8 }
    private var bottomPadding: CGFloat { isCompact ? 22 : 18 }

    var body: some View {
        ZStack(alignment: .bottom) {
            Rectangle()
                .fill(Color.black.opacity(0.001))
                .frame(height: controlHeight + 36)
                .contentShape(Rectangle())

            HStack(spacing: barSpacing) {
                LeftCircleButton(systemImage: leftSystemImage, isEnabled: leftEnabled)

                PillButton(style: style, info: pillInfo, onTap: onPillTap)

                if let presets = rightPresets {
                    Menu {
                        ForEach(presets, id: \.self) { minutes in
                            Button("\(minutes) min") {
                                onPresetSelect(minutes)
                            }
                        }
                    } label: {
                        CircleLabel(systemImage: rightSystemImage)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                } else {
                    CircleButton(
                        systemImage: rightSystemImage,
                        action: onRightTap,
                        glassID: rightGlassID,
                        namespace: glassNamespace
                    )
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, bottomPadding)
        }
        .frame(maxWidth: .infinity, alignment: .bottom)
        .frame(maxHeight: .infinity, alignment: .bottom)
        .allowsHitTesting(true)
        .ignoresSafeArea(edges: .bottom)
        .zIndex(2)
    }

    private func LeftCircleButton(systemImage: String, isEnabled: Bool) -> some View {
        CircleButton(
            systemImage: systemImage,
            action: {
                if didTriggerLeftLongPress {
                    didTriggerLeftLongPress = false
                    return
                }
                if isEnabled {
                    onLeftTap()
                }
            },
            longPressAction: onLeftLongPress,
            isPressed: isLeftPressed,
            isEnabled: isEnabled
        )
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    if !isLeftPressed {
                        withAnimation(.easeOut(duration: 0.15)) {
                            isLeftPressed = true
                        }
                        startLeftLongPressTimer()
                    }
                }
                .onEnded { _ in
                    withAnimation(.easeOut(duration: 0.15)) {
                        isLeftPressed = false
                    }
                    cancelLeftLongPressTimer()
                }
        )
    }

    private func CircleButton(
        systemImage: String,
        action: @escaping () -> Void,
        longPressAction: (() -> Void)? = nil,
        isPressed: Bool = false,
        isEnabled: Bool = true,
        glassID: String? = nil,
        namespace: Namespace.ID? = nil
    ) -> some View {
        Button(action: action) {
            CircleLabel(systemImage: systemImage, isEnabled: isEnabled)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .applyGlassID(glassID, namespace: namespace)
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.white.opacity(0.45), lineWidth: 1.2)
                .opacity(isPressed ? 1 : 0)
                .clipShape(RoundedRectangle(cornerRadius: circleCornerRadius, style: .continuous))
        )
    }

    private func startLeftLongPressTimer() {
        didTriggerLeftLongPress = false
        let task = DispatchWorkItem {
            didTriggerLeftLongPress = true
            onLeftLongPress()
        }
        leftLongPressTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: task)
    }

    private func cancelLeftLongPressTimer() {
        leftLongPressTask?.cancel()
        leftLongPressTask = nil
    }

    private func CircleLabel(systemImage: String, isEnabled: Bool = true) -> some View {
        Image(systemName: systemImage)
            .font(.system(size: circleIconSize, weight: .semibold))
            .foregroundStyle(isEnabled ? (colorScheme == .dark ? Color.white : Color.black) : Color.secondary)
            .frame(width: circleSize, height: circleSize)
            .opacity(isEnabled ? 1 : 0.5)
    }

    private struct PillButton: View {
        let style: BottomBarStyleSelection
        let info: PillInfo
        let onTap: () -> Void

        private var isCompact: Bool { style == .compact }
        private var pillHeight: CGFloat { isCompact ? 54 : 88 }
        private var pillCornerRadius: CGFloat { isCompact ? 27 : 44 }

        var body: some View {
            Button(action: onTap) {
                RoundedRectangle(cornerRadius: pillCornerRadius, style: .continuous)
                    .fill(Color.white.opacity(0.08))
                    .frame(height: pillHeight)
                    .frame(maxWidth: .infinity)
                    .overlay(
                        Group {
                            if isCompact {
                                Text(info.compactText)
                                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                                    .foregroundStyle(Color.primary)
                                    .lineLimit(1)
                            } else {
                                VStack(spacing: 4) {
                                    Text(info.title)
                                        .font(.system(size: 20, weight: .semibold, design: .rounded))
                                        .foregroundStyle(Color.primary)
                                        .lineLimit(1)

                                    Text(info.subtitle)
                                        .font(.system(size: 15, weight: .medium, design: .rounded))
                                        .foregroundStyle(Color.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                    )
                    .glassEffect(.regular, in: .rect(cornerRadius: pillCornerRadius))
            }
            .buttonStyle(PressButtonStyle())
        }
    }
}

private extension View {
    @ViewBuilder
    func applyGlassID(_ id: String?, namespace: Namespace.ID?) -> some View {
        if let id, let namespace {
            self.glassEffectID(id, in: namespace)
        } else {
            self
        }
    }
}

struct PressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.985 : 1.0)
            .opacity(configuration.isPressed ? 0.9 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

private struct AllDayTimelineSection: View {
    let events: [DayEvent]
    let theme: Theme
    let onEventTap: (DayEvent) -> Void

    var body: some View {
        VStack(spacing: 8) {
            ForEach(events) { event in
                Button(action: { onEventTap(event) }) {
                    HStack(spacing: 10) {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(event.color)
                            .frame(width: 8, height: 28)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(event.title)
                                .font(.system(size: 15, weight: .semibold, design: .rounded))
                                .foregroundStyle(theme.textPrimary)
                                .lineLimit(1)

                            Text(event.calendarName ?? "All day")
                                .font(.system(size: 12, weight: .medium, design: .rounded))
                                .foregroundStyle(theme.textSecondary)
                                .lineLimit(1)
                        }

                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(Color.white.opacity(theme.colorScheme == .dark ? 0.07 : 0.72))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(theme.cardStroke, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .glassEffect(.regular, in: .rect(cornerRadius: 18))
            }
        }
    }
}


private struct TimeSectionHeader: View {
    let title: String
    let systemImage: String
    let theme: Theme

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(theme.sectionIcon)

            Text(title)
                .font(.system(size: 19, weight: .semibold, design: .rounded))
                .foregroundStyle(theme.textPrimary)

            Rectangle()
                .fill(theme.divider)
                .frame(height: 1)
        }
    }
}

private struct TimelineSectionNoPlansCard: View {
    let title: String
    let subtitle: String
    let theme: Theme
    let onAdd: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            Text(title)
                .font(.system(size: 18, weight: .semibold, design: .rounded))
                .foregroundStyle(theme.textPrimary)
            Text(subtitle)
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(theme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)

            Button(action: onAdd) {
                HStack(spacing: 8) {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 16, weight: .semibold))
                    Text("Add event")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                }
                .foregroundStyle(theme.textPrimary)
                .padding(.vertical, 8)
                .padding(.horizontal, 12)
                .background(
                    Capsule(style: .continuous)
                        .fill(theme.cardBackground(for: theme.noPlans))
                )
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
    }
}

private struct TimelineNoPlansRow: View {
    let label: String
    let theme: Theme
    let isPast: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            Text(label)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(isPast ? theme.textMuted : theme.textSecondary)
                .frame(width: 46, alignment: .leading)

            Text("No plans")
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .foregroundStyle(isPast ? theme.textMuted : theme.noPlans)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 6)
        }
        .opacity(isPast ? 0.6 : 1.0)
        .saturation(isPast ? 0.2 : 1.0)
    }
}

private struct TimelineEventRow: View {
    let event: DayEvent
    let theme: Theme
    let isCurrent: Bool
    let isNext: Bool
    let isPast: Bool
    let date: Date
    let overlapsPrev: Bool
    let overlapsNext: Bool
    let overlapAmount: CGFloat
    let zIndex: Double
    let glassID: String
    let glassNamespace: Namespace.ID

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            Text(event.startTimeLabel)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(theme.timeLabel)
                .frame(width: 46, alignment: .leading)
                .frame(minHeight: EventCard.cardMinHeight)

            EventCard(
                event: event,
                theme: theme,
                isPast: isPast,
                isHighlighted: isCurrent || isNext,
                date: date
            )
            .glassEffectID(glassID, in: glassNamespace)
        }
        .opacity(isPast ? 0.6 : 1.0)
        .saturation(isPast ? 0.2 : 1.0)
        .padding(.top, isNext ? 12 : 0)
        .padding(.top, overlapsPrev ? -overlapAmount : 0)
        .padding(.bottom, overlapsNext ? -overlapAmount : 0)
        .zIndex(zIndex)
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color.white.opacity(isCurrent ? 0.08 : 0.0))
        )
    }
}

private struct EventCard: View {
    static let cardMinHeight: CGFloat = 108

    let event: DayEvent
    let theme: Theme
    let isPast: Bool
    let isHighlighted: Bool
    let date: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(theme.iconBackground(for: event.color))
                        .frame(width: 26, height: 26)
                    Image(systemName: "calendar")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(event.color)
                }

                Text(event.category)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(isPast ? theme.textMuted : theme.textSecondary)

                Text(event.durationLabel)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(theme.badgeBackground(for: event.color))
                    .foregroundStyle(event.color)
                    .clipShape(Capsule())
            }

            Text(event.title)
                .font(.system(size: 18, weight: .semibold, design: .rounded))
                .foregroundStyle(isPast ? theme.textMuted : theme.textPrimary)

            HStack(spacing: 16) {
                InfoChip(icon: "clock", text: event.timeRange(on: date), theme: theme)

                if let location = event.location {
                    InfoChip(icon: "mappin.and.ellipse", text: location, theme: theme)
                }
            }
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, minHeight: Self.cardMinHeight, alignment: .leading)
        .clipShape(RoundedRectangle(cornerRadius: 24))
        .glassEffect(
            .regular
                .tint(event.color.opacity(0.35))
                .interactive(),
            in: .rect(cornerRadius: 24)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color.white.opacity(isHighlighted ? 0.18 : 0.0))
        )
        .shadow(color: event.color.opacity(0.25), radius: 16, x: 0, y: 8)
        .shadow(color: isHighlighted ? event.color.opacity(0.35) : .clear, radius: 18, x: 0, y: 10)
    }
}

private struct TimelineHourBlock: View {
    let hour: CalendarHour
    let events: [DayEvent]
    let allTimedEvents: [DayEvent]
    let currentEventID: UUID?
    let nextEventID: UUID?
    let theme: Theme
    let isPastEvent: (DayEvent) -> Bool
    let date: Date
    let onEventTap: (DayEvent) -> Void
    private let overlapAmount: CGFloat = 8
    @Namespace private var glassNamespace

    var body: some View {
        Group {
            if events.isEmpty {
                VStack(spacing: 12) {
                    TimelineNoPlansRow(label: hour.label, theme: theme, isPast: isPastTime(totalMinutes: hour.hour * 60))
                }
            } else {
                let orderedEvents = events.sorted { $0.startMinutes < $1.startMinutes }
                VStack(spacing: 12) {
                    ForEach(Array(orderedEvents.enumerated()), id: \.element.id) { index, event in
                        let eventEnd = event.startMinutes + max(event.durationMinutes, 0)
                        let overlapsPrev = orderedEvents[..<index].contains { prev in
                            let prevEnd = prev.startMinutes + max(prev.durationMinutes, 0)
                            return event.startMinutes < prevEnd
                        }
                        let overlapsNext = orderedEvents.indices.contains(index + 1) && orderedEvents[(index + 1)...].contains { next in
                            return next.startMinutes < eventEnd
                        }
                        TimelineEventRow(
                            event: event,
                            theme: theme,
                            isCurrent: event.id == currentEventID,
                            isNext: event.id == nextEventID,
                            isPast: isPastEvent(event),
                            date: date,
                            overlapsPrev: overlapsPrev,
                            overlapsNext: overlapsNext,
                            overlapAmount: overlapAmount,
                            zIndex: Double(1000 - index),
                            glassID: event.id.uuidString,
                            glassNamespace: glassNamespace
                        )
                        .id(event.id)
                        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .onTapGesture {
                            onEventTap(event)
                        }

                        if shouldShowNoPlansResume(after: event, at: index, in: orderedEvents) {
                            TimelineNoPlansRow(
                                label: timeLabel(for: event.startMinutes + max(event.durationMinutes, 0)),
                                theme: theme,
                                isPast: isPastTime(totalMinutes: event.startMinutes + max(event.durationMinutes, 0))
                            )
                        }
                    }
                }
            }
        }
        .background(
            GeometryReader { proxy in
                Color.clear.preference(
                    key: HourOffsetPreferenceKey.self,
                    value: [hour.hour: proxy.frame(in: .named("timeline")).minY]
                )
            }
        )
    }

    private func shouldShowNoPlansResume(after event: DayEvent, at index: Int, in orderedEvents: [DayEvent]) -> Bool {
        let eventEnd = event.startMinutes + max(event.durationMinutes, 0)
        guard eventEnd % 60 != 0 else { return false }

        let nextHourBoundary = ((eventEnd / 60) + 1) * 60
        let remainingEvents = orderedEvents.suffix(from: index + 1)

        guard !remainingEvents.contains(where: { $0.startMinutes < nextHourBoundary }) else { return false }

        return !allTimedEvents.contains { other in
            guard other.id != event.id else { return false }
            let otherEnd = other.startMinutes + max(other.durationMinutes, 0)
            return other.startMinutes < nextHourBoundary && otherEnd > eventEnd
        }
    }

    private func timeLabel(for totalMinutes: Int) -> String {
        let hour = (totalMinutes / 60) % 24
        let minute = totalMinutes % 60
        return String(format: "%02d:%02d", hour, minute)
    }

    private func isPastTime(totalMinutes: Int) -> Bool {
        let calendar = Calendar.current
        let rowDay = calendar.startOfDay(for: date)
        let today = calendar.startOfDay(for: Date())

        if rowDay < today {
            return true
        }
        if rowDay > today {
            return false
        }

        let now = Date()
        let components = calendar.dateComponents([.hour, .minute], from: now)
        let nowMinutes = (components.hour ?? 0) * 60 + (components.minute ?? 0)
        return totalMinutes < nowMinutes
    }
}

private struct AllDayEventsRow: View {
    let events: [DayEvent]
    let theme: Theme
    let onTap: (DayEvent) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(events) { event in
                Button(action: { onTap(event) }) {
                    HStack(alignment: .top, spacing: 10) {
                        Circle()
                            .fill(event.color)
                            .frame(width: 8, height: 8)
                            .padding(.top, 6)

                        VStack(alignment: .leading, spacing: 4) {
                            Text(event.title)
                                .font(.system(size: 15, weight: .semibold, design: .rounded))
                                .foregroundStyle(theme.textPrimary)
                                .lineLimit(2)

                            if let location = event.location, !location.isEmpty {
                                Text(location)
                                    .font(.system(size: 12, weight: .medium, design: .rounded))
                                    .foregroundStyle(theme.textMuted)
                                    .lineLimit(1)
                            }
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(event.color.opacity(theme.colorScheme == .dark ? 0.25 : 0.18))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(event.color.opacity(0.25), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 4)
    }
}

private struct InfoChip: View {
    let icon: String
    let text: String
    let theme: Theme

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(theme.textMuted)
            Text(text)
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(theme.textMuted)
                .lineLimit(1)
        }
    }
}

private struct CalendarHour: Identifiable {
    let id = UUID()
    let hour: Int
    let label: String

    static var all: [CalendarHour] {
        (0...23).map { hour in
            CalendarHour(hour: hour, label: label(for: hour))
        }
    }

    static func label(for hour: Int) -> String {
        String(format: "%02d:00", hour)
    }
}

private struct HourOffsetPreferenceKey: PreferenceKey {
    static var defaultValue: [Int: CGFloat] = [:]

    static func reduce(value: inout [Int: CGFloat], nextValue: () -> [Int: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: { $1 })
    }
}

private struct Theme {
    let colorScheme: ColorScheme
    let palette: AppThemePalette

    var backgroundTop: Color {
        colorScheme == .dark ? palette.darkTop : palette.lightTop
    }

    var backgroundBottom: Color {
        colorScheme == .dark ? palette.darkBottom : palette.lightBottom
    }

    var textPrimary: Color {
        colorScheme == .dark
            ? Color(red: 0.93, green: 0.95, blue: 1.0)
            : Color(red: 0.14, green: 0.16, blue: 0.22)
    }

    var textSecondary: Color {
        colorScheme == .dark
            ? Color(red: 0.78, green: 0.82, blue: 0.9)
            : Color(red: 0.33, green: 0.38, blue: 0.5)
    }

    var textMuted: Color {
        colorScheme == .dark
            ? Color(red: 0.7, green: 0.74, blue: 0.84)
            : Color(red: 0.44, green: 0.5, blue: 0.62)
    }

    var timeLabel: Color {
        colorScheme == .dark
            ? Color(red: 0.74, green: 0.78, blue: 0.9)
            : Color(red: 0.46, green: 0.5, blue: 0.62)
    }

    var noPlans: Color {
        colorScheme == .dark
            ? Color(red: 0.88, green: 0.9, blue: 0.98)
            : Color(red: 0.29, green: 0.32, blue: 0.42)
    }

    var sectionIcon: Color {
        colorScheme == .dark
            ? Color(red: 0.98, green: 0.52, blue: 0.6)
            : Color(red: 0.89, green: 0.36, blue: 0.43)
    }

    var divider: Color {
        colorScheme == .dark
            ? Color(red: 0.2, green: 0.24, blue: 0.34)
            : Color(red: 0.88, green: 0.91, blue: 0.96)
    }

    var cardStroke: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.18)
            : Color.white.opacity(0.8)
    }

    var shadow: Color {
        colorScheme == .dark
            ? Color.black.opacity(0.45)
            : Color.black.opacity(0.08)
    }

    func cardBackground(for accent: Color) -> Color {
        colorScheme == .dark
            ? accent.opacity(0.28)
            : accent.opacity(0.17)
    }

    func badgeBackground(for accent: Color) -> Color {
        colorScheme == .dark
            ? accent.opacity(0.35)
            : accent.opacity(0.22)
    }

    func iconBackground(for accent: Color) -> Color {
        colorScheme == .dark
            ? accent.opacity(0.32)
            : accent.opacity(0.2)
    }
}
