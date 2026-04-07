import SwiftUI

struct FocusTimerView: View {
    enum Selection: Equatable {
        case none
        case task(Task)
    }

    let date: Date
    @Binding var selection: Selection
    @Binding var startTrigger: Int
    @Binding var finishTrigger: Int
    @Binding var presetMinutes: Int
    @Binding var isRunning: Bool
    let onCompleteTask: (Task) -> Void
    let onFinish: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(AppIconModel.storageKey) private var selectedAppIconRawValue = AppIcon.primary.rawValue
    @AppStorage("focusIsRunning") private var storedIsRunning = false
    @AppStorage("focusEndTimestamp") private var storedEndTimestamp: Double = 0
    @AppStorage("focusRemainingSeconds") private var storedRemainingSeconds: Int = 30 * 60
    @AppStorage("focusTotalSeconds") private var storedTotalSeconds: Int = 30 * 60
    @AppStorage("focusDidComplete") private var focusDidComplete = false

    @State private var showDurationPicker = false
    @State private var sliderMinutes: Double = 30
    @State private var showDoneOverlay = false
    @State private var lastSessionMinutes: Int = 30

    private var hasPausedSession: Bool {
        !storedIsRunning
            && storedRemainingSeconds > 0
            && storedRemainingSeconds < storedTotalSeconds
            && !focusDidComplete
    }

    var body: some View {
        ZStack {
            backgroundView
            contentView

            if showDoneOverlay {
                doneOverlay
            }
        }
        .onAppear {
            sliderMinutes = Double(presetMinutes)
            if !storedIsRunning && !hasPausedSession {
                applyPreset(minutes: presetMinutes)
            }
            isRunning = storedIsRunning
            syncFocusState()
        }
        .onChange(of: presetMinutes) { _, newValue in
            sliderMinutes = Double(newValue)
            if !storedIsRunning && !hasPausedSession {
                applyPreset(minutes: newValue)
            }
        }
        .onChange(of: selection) { _, _ in
            if !storedIsRunning {
                storedEndTimestamp = 0
            }
            syncFocusState()
        }
        .onChange(of: startTrigger) { _, _ in
            toggleTimer()
            syncFocusState()
        }
        .onChange(of: finishTrigger) { _, _ in
            completeSelectedTaskAndFinish()
        }
        .onChange(of: storedIsRunning) { _, newValue in
            isRunning = newValue
            syncFocusState()
        }
        .onChange(of: storedEndTimestamp) { _, _ in
            syncFocusState()
        }
        .onChange(of: storedRemainingSeconds) { _, _ in
            syncFocusState()
        }
        .onChange(of: storedTotalSeconds) { _, _ in
            syncFocusState()
        }
    }

    private var backgroundView: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let progressValue = backgroundProgress(at: context.date)

            GeometryReader { proxy in
                ZStack(alignment: .top) {
                    LinearGradient(
                        colors: backgroundColors,
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )

                    Rectangle()
                        .fill(timerPrimaryColor.opacity(colorScheme == .dark ? 0.18 : 0.22))
                        .frame(height: proxy.size.height * progressValue, alignment: .top)
                        .frame(maxHeight: .infinity, alignment: .top)
                        .blur(radius: 18)
                        .animation(.easeInOut(duration: 0.6), value: progressValue)
                }
                .ignoresSafeArea()
            }
        }
    }

    private var contentView: some View {
        VStack(spacing: 24) {
            Spacer()

            timerDisplay

            if showDurationPicker && !storedIsRunning {
                durationPicker
            }

            VStack(spacing: 8) {
                Text(focusTitle)
                    .font(.system(size: 24, weight: .semibold, design: .rounded))
                    .foregroundStyle(timerPrimaryColor)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)

                Text(storedIsRunning ? "Focus session in progress" : "Start a session from any task in your list")
                    .font(.system(size: 15, weight: .medium, design: .rounded))
                    .foregroundStyle(timerSecondaryColor)
            }
            .padding(.horizontal, 32)

            Spacer()
        }
        .padding(.bottom, 120)
    }

    private var timerDisplay: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let now = context.date
            let remaining = remainingSeconds(at: now)

            if storedIsRunning, remaining == 0 {
                DispatchQueue.main.async {
                    lastSessionMinutes = max(storedTotalSeconds / 60, 1)
                    storedIsRunning = false
                    storedEndTimestamp = 0
                    storedRemainingSeconds = 0
                    focusDidComplete = true
                    showDoneOverlay = true
                }
            }

            return VStack(spacing: 12) {
                VStack(spacing: 6) {
                    Text(timerLabel(for: remaining))
                        .font(.system(size: 68, weight: .semibold, design: .rounded))
                        .foregroundStyle(timerPrimaryColor)

                    if let label = endLabel(at: now) {
                        Text(label)
                            .font(.system(size: 14, weight: .medium, design: .rounded))
                            .foregroundStyle(timerSecondaryColor)
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 26)
                .frame(maxWidth: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 30, style: .continuous)
                        .fill(Color.white.opacity(colorScheme == .dark ? 0.08 : 0.76))
                        .overlay(
                            RoundedRectangle(cornerRadius: 30, style: .continuous)
                                .stroke(Color.white.opacity(colorScheme == .dark ? 0.12 : 0.42), lineWidth: 1)
                        )
                )
                .glassEffect(.regular, in: .rect(cornerRadius: 30))

                if !storedIsRunning {
                    Button(action: {
                        withAnimation(.easeOut(duration: 0.2)) {
                            showDurationPicker.toggle()
                        }
                    }) {
                        Label("Adjust duration", systemImage: "slider.horizontal.3")
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .foregroundStyle(timerPrimaryColor)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(
                                Capsule()
                                    .fill(Color.white.opacity(colorScheme == .dark ? 0.08 : 0.7))
                                    .overlay(
                                        Capsule()
                                            .stroke(Color.white.opacity(colorScheme == .dark ? 0.12 : 0.35), lineWidth: 1)
                                    )
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 24)
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: storedIsRunning)
    }

    private var durationPicker: some View {
        VStack(spacing: 12) {
            Text("Duration: \(Int(sliderMinutes)) min")
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .foregroundStyle(timerSecondaryColor)

            Slider(value: $sliderMinutes, in: 5...120, step: 5)
                .tint(timerPrimaryColor)
                .onChange(of: sliderMinutes) { _, newValue in
                    applyPreset(minutes: Int(newValue))
                }
        }
        .padding(.horizontal, 32)
    }

    private var backgroundColors: [Color] {
        let palette = AppIcon.current(from: selectedAppIconRawValue).themePalette
        if colorScheme == .dark {
            return [palette.darkTop, palette.darkBottom]
        }
        return [palette.lightTop, palette.lightBottom]
    }

    private var timerPrimaryColor: Color {
        if colorScheme == .dark {
            return Color(red: 0.45, green: 0.72, blue: 1.0)
        }
        return Color(red: 0.2, green: 0.45, blue: 0.9)
    }

    private var timerSecondaryColor: Color {
        colorScheme == .dark ? Color.white.opacity(0.8) : Color.black.opacity(0.6)
    }

    private func endLabel(at now: Date) -> String? {
        let formatter = DateFormatter()
        formatter.dateFormat = "'Ends at' HH:mm"

        if let endDate = activeEndDate {
            return formatter.string(from: endDate)
        }

        guard !storedIsRunning else { return nil }
        return formatter.string(from: now.addingTimeInterval(TimeInterval(max(storedRemainingSeconds, 0))))
    }

    private var activeEndDate: Date? {
        guard storedIsRunning, storedEndTimestamp > 0 else { return nil }
        return Date(timeIntervalSince1970: storedEndTimestamp)
    }

    private func remainingSeconds(at now: Date) -> Int {
        if let endDate = activeEndDate {
            return max(Int(endDate.timeIntervalSince(now)), 0)
        }
        return max(storedRemainingSeconds, 0)
    }

    private func backgroundProgress(at now: Date) -> CGFloat {
        let total = max(storedTotalSeconds, 1)
        let remaining = remainingSeconds(at: now)
        let completed = 1 - (CGFloat(remaining) / CGFloat(total))
        return max(min(completed, 1), 0)
    }

    private func timerLabel(for remaining: Int) -> String {
        let minutes = remaining / 60
        let seconds = remaining % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }

    private func applyPreset(minutes: Int) {
        let total = max(minutes * 60, 60)
        storedTotalSeconds = total
        storedRemainingSeconds = total
        storedEndTimestamp = 0
        storedIsRunning = false
    }

    private var focusTitle: String {
        switch selection {
        case .none:
            return "Select a task from your list"
        case .task(let task):
            return task.title
        }
    }

    private func toggleTimer() {
        let now = Date()
        if storedIsRunning {
            pauseTimer(now: now)
        } else {
            startTimer(now: now)
        }
    }

    private var doneOverlay: some View {
        ZStack {
            Color.black.opacity(0.35)
                .ignoresSafeArea()
                .blur(radius: 1)

            VStack(spacing: 16) {
                Text("Session complete")
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .foregroundStyle(timerPrimaryColor)

                Text("Focused for \(lastSessionMinutes) min")
                    .font(.system(size: 16, weight: .medium, design: .rounded))
                    .foregroundStyle(timerSecondaryColor)

                if case .task(let task) = selection {
                    Button(action: {
                        onCompleteTask(task)
                        finishSession()
                        onFinish()
                    }) {
                        Text("Mark task done")
                            .font(.system(size: 17, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.white)
                            .padding(.vertical, 12)
                            .padding(.horizontal, 24)
                            .background(
                                Capsule()
                                    .fill(timerPrimaryColor)
                            )
                    }
                }

                Button(action: {
                    finishSession()
                    onFinish()
                }) {
                    Text("Finish")
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.white)
                        .padding(.vertical, 12)
                        .padding(.horizontal, 24)
                        .background(
                            Capsule()
                                .fill(timerPrimaryColor.opacity(0.7))
                        )
                }
            }
            .padding(24)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .stroke(Color.white.opacity(0.35), lineWidth: 1)
                    )
            )
            .glassEffect(.regular, in: .rect(cornerRadius: 24))
        }
        .transition(.opacity)
        .animation(.easeInOut(duration: 0.25), value: showDoneOverlay)
    }

    private func finishSession() {
        showDoneOverlay = false
        storedIsRunning = false
        storedEndTimestamp = 0
        storedRemainingSeconds = storedTotalSeconds
        focusDidComplete = false
    }

    private func completeSelectedTaskAndFinish() {
        if case .task(let task) = selection {
            onCompleteTask(task)
        }
        finishSession()
        syncFocusState()
        onFinish()
    }

    private func startTimer(now: Date) {
        focusDidComplete = false
        let remaining = max(storedRemainingSeconds, 1)
        storedEndTimestamp = now.addingTimeInterval(TimeInterval(remaining)).timeIntervalSince1970
        storedTotalSeconds = max(storedTotalSeconds, remaining)
        storedIsRunning = true
    }

    private func pauseTimer(now: Date) {
        if let endDate = activeEndDate {
            storedRemainingSeconds = max(Int(endDate.timeIntervalSince(now)), 0)
        }
        storedEndTimestamp = 0
        storedIsRunning = false
    }

    private func syncFocusState() {
        WidgetSharedStore.writeFocusState(
            isRunning: storedIsRunning,
            endTimestamp: storedEndTimestamp,
            remainingSeconds: storedRemainingSeconds,
            totalSeconds: storedTotalSeconds,
            title: selection.titleForNotification
        )
    }
}

extension FocusTimerView.Selection {
    var titleForNotification: String {
        switch self {
        case .none:
            return "Focus session complete"
        case .task(let task):
            return task.title
        }
    }
}
