import SwiftUI

struct MonthPickerView: View {
    let selectedDate: Date
    let onSelect: (Date) -> Void
    let onDismiss: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(AppIconModel.storageKey) private var selectedAppIconRawValue = AppIcon.primary.rawValue

    private let monthRange = Array(-12...12)

    private var currentMonthDate: Date {
        let now = Date()
        return Calendar.current.date(from: Calendar.current.dateComponents([.year, .month], from: now)) ?? now
    }

    var body: some View {
        let currentIndex = monthRange.firstIndex(of: 0) ?? 12

        ZStack(alignment: .bottom) {
            backgroundLayer

            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 14) {
                        ForEach(monthRange.indices, id: \.self) { index in
                            MonthGrid(
                                baseDate: currentMonthDate,
                                monthOffset: monthRange[index],
                                selectedDate: selectedDate,
                                onSelect: onSelect
                            )
                            .id(index)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 18)
                    .padding(.bottom, 92)
                }
                .onAppear {
                    DispatchQueue.main.async {
                        proxy.scrollTo(currentIndex, anchor: .top)
                    }
                }

                VStack {
                    Spacer()

                    Button {
                        withAnimation(.spring(response: 0.36, dampingFraction: 0.88)) {
                            proxy.scrollTo(currentIndex, anchor: .top)
                        }
                    } label: {
                        Label("Today", systemImage: "scope")
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 18)
                            .frame(height: 42)
                    }
                    .buttonStyle(.plain)
                    .background(
                        Capsule()
                            .fill(Color.white.opacity(colorScheme == .dark ? 0.14 : 0.76))
                            .overlay(
                                Capsule()
                                    .stroke(Color.white.opacity(colorScheme == .dark ? 0.18 : 0.52), lineWidth: 1)
                            )
                    )
                    .glassEffect(.regular, in: .capsule)
                    .padding(.bottom, 18)
                }
                .padding(.horizontal, 16)
            }
        }
        .ignoresSafeArea()
    }

    private var backgroundLayer: some View {
        let palette = AppIcon.current(from: selectedAppIconRawValue).themePalette
        return ZStack {
            Rectangle()
                .fill(Color.black.opacity(colorScheme == .dark ? 0.42 : 0.18))
                .ignoresSafeArea()
                .onTapGesture {
                    onDismiss()
                }

            LinearGradient(
                colors: colorScheme == .dark
                    ? [palette.darkTop, palette.darkBottom]
                    : [palette.lightTop, palette.lightBottom],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()
        }
    }
}

private struct MonthGrid: View {
    let baseDate: Date
    let monthOffset: Int
    let selectedDate: Date
    let onSelect: (Date) -> Void

    @Environment(\.colorScheme) private var colorScheme

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 7)

    var body: some View {
        let calendar = Calendar.current
        let monthStart = calendar.date(byAdding: .month, value: monthOffset, to: baseDate) ?? baseDate
        let monthRange = calendar.range(of: .day, in: .month, for: monthStart) ?? 1..<32
        let firstWeekday = calendar.component(.weekday, from: monthStart)
        let leadingOffset = (firstWeekday + 5) % 7
        let gridStart = calendar.date(byAdding: .day, value: -leadingOffset, to: monthStart) ?? monthStart

        VStack(alignment: .leading, spacing: 12) {
            Text(monthStart.formatted(.dateTime.month(.wide).year()))
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .foregroundStyle(.primary)

            HStack(spacing: 8) {
                ForEach(weekdaySymbols(), id: \.self) { symbol in
                    Text(symbol)
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }

            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(0..<42, id: \.self) { index in
                    let date = calendar.date(byAdding: .day, value: index, to: gridStart) ?? gridStart
                    let day = calendar.component(.day, from: date)
                    let isCurrentMonth = calendar.isDate(date, equalTo: monthStart, toGranularity: .month) && monthRange.contains(day)

                    if isCurrentMonth {
                        DayCell(
                            day: day,
                            isSelected: calendar.isDate(date, inSameDayAs: selectedDate),
                            isToday: calendar.isDateInToday(date),
                            onSelect: { onSelect(date) }
                        )
                    } else {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.clear)
                            .frame(height: 38)
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.07) : Color.white.opacity(0.82))
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(Color.white.opacity(colorScheme == .dark ? 0.12 : 0.5), lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.18 : 0.08), radius: 18, y: 8)
        )
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
    }

    private func weekdaySymbols() -> [String] {
        let symbols = Calendar.current.shortStandaloneWeekdaySymbols
        let mondayFirst = Array(symbols[1...] + symbols[..<1])
        return mondayFirst.map { String($0.prefix(2)).uppercased() }
    }
}

private struct DayCell: View {
    let day: Int
    let isSelected: Bool
    let isToday: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(backgroundFill)

                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(borderColor, lineWidth: borderColor == .clear ? 0 : 1.25)

                Text("\(day)")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(isSelected ? Color.white : Color.primary)
            }
            .frame(maxWidth: .infinity, minHeight: 38)
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var backgroundFill: some ShapeStyle {
        if isSelected {
            return AnyShapeStyle(
                LinearGradient(
                    colors: [Color.accentColor, Color.accentColor.opacity(0.78)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        }

        if isToday {
            return AnyShapeStyle(Color.accentColor.opacity(0.1))
        }

        return AnyShapeStyle(Color.clear)
    }

    private var borderColor: Color {
        isToday && !isSelected ? Color.accentColor.opacity(0.4) : .clear
    }
}
