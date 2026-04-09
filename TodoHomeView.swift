import SwiftUI
import UIKit

struct Task: Identifiable, Equatable, Codable {
    let id: UUID
    let title: String
    var isCompleted: Bool
    let priority: Priority
    let date: Date
    let isCarriedOver: Bool
    let createdAt: Date
    var dueDate: Date?
    var dueTimeEnabled: Bool
    var repeatRule: RepeatRule?
    var repeatAnchorDate: Date?
    var recurrenceID: UUID?
    var lineageID: UUID?
    var reminderID: String?
    var reminderListName: String?
    var updatedAt: Date
    var isDeleted: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case isCompleted
        case priority
        case date
        case isCarriedOver
        case createdAt
        case dueDate
        case dueTimeEnabled
        case repeatRule
        case repeatAnchorDate
        case recurrenceID
        case lineageID
        case reminderID
        case reminderListName
        case updatedAt
        case isDeleted
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        isCompleted = try container.decode(Bool.self, forKey: .isCompleted)
        priority = try container.decode(Priority.self, forKey: .priority)
        date = try container.decode(Date.self, forKey: .date)
        isCarriedOver = try container.decode(Bool.self, forKey: .isCarriedOver)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        dueDate = try container.decodeIfPresent(Date.self, forKey: .dueDate)
        if let storedDueTimeEnabled = try container.decodeIfPresent(Bool.self, forKey: .dueTimeEnabled) {
            dueTimeEnabled = storedDueTimeEnabled
        } else if let dueDate {
            let calendar = Calendar.current
            dueTimeEnabled = dueDate != calendar.startOfDay(for: dueDate)
        } else {
            dueTimeEnabled = false
        }
        repeatRule = try container.decodeIfPresent(RepeatRule.self, forKey: .repeatRule)
        repeatAnchorDate = try container.decodeIfPresent(Date.self, forKey: .repeatAnchorDate)
        recurrenceID = try container.decodeIfPresent(UUID.self, forKey: .recurrenceID)
        lineageID = try container.decodeIfPresent(UUID.self, forKey: .lineageID)
        reminderID = try container.decodeIfPresent(String.self, forKey: .reminderID)
        reminderListName = try container.decodeIfPresent(String.self, forKey: .reminderListName)
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt
        isDeleted = try container.decodeIfPresent(Bool.self, forKey: .isDeleted) ?? false
        if repeatRule != nil {
            repeatAnchorDate = Calendar.current.startOfDay(for: repeatAnchorDate ?? date)
            recurrenceID = recurrenceID ?? id
        } else {
            repeatAnchorDate = nil
            recurrenceID = nil
        }
    }

    init(
        id: UUID = UUID(),
        title: String,
        priority: Priority,
        isCompleted: Bool = false,
        date: Date,
        isCarriedOver: Bool = false,
        createdAt: Date = Date(),
        dueDate: Date? = nil,
        dueTimeEnabled: Bool = false,
        repeatRule: RepeatRule? = nil,
        repeatAnchorDate: Date? = nil,
        recurrenceID: UUID? = nil,
        lineageID: UUID? = nil,
        reminderID: String? = nil,
        reminderListName: String? = nil,
        updatedAt: Date = Date(),
        isDeleted: Bool = false
    ) {
        self.id = id
        self.title = title
        self.priority = priority
        self.isCompleted = isCompleted
        self.date = date
        self.isCarriedOver = isCarriedOver
        self.createdAt = createdAt
        self.dueDate = dueDate
        self.dueTimeEnabled = dueDate == nil ? false : dueTimeEnabled
        self.repeatRule = repeatRule
        self.repeatAnchorDate = repeatRule == nil ? nil : Calendar.current.startOfDay(for: repeatAnchorDate ?? date)
        self.recurrenceID = repeatRule == nil ? nil : (recurrenceID ?? id)
        self.lineageID = reminderID == nil ? lineageID : nil
        self.reminderID = reminderID
        self.reminderListName = reminderListName
        self.updatedAt = updatedAt
        self.isDeleted = isDeleted
    }

    enum Priority: String, CaseIterable, Equatable, Codable {
        case high
        case important
        case nice

        var themeColor: Color {
            switch self {
            case .high:
                return Color(red: 0.98, green: 0.45, blue: 0.36)
            case .important:
                return Color(red: 0.98, green: 0.66, blue: 0.28)
            case .nice:
                return Color(red: 0.3, green: 0.7, blue: 0.55)
            }
        }
    }

    enum RepeatRule: String, CaseIterable, Equatable, Codable {
        case daily
        case weekly
        case monthly
        case yearly

        var title: String {
            switch self {
            case .daily: return "Daily"
            case .weekly: return "Weekly"
            case .monthly: return "Monthly"
            case .yearly: return "Yearly"
            }
        }

        var shortTitle: String {
            switch self {
            case .daily: return "Daily"
            case .weekly: return "Weekly"
            case .monthly: return "Monthly"
            case .yearly: return "Yearly"
            }
        }
    }
}

struct TodoHomeView: View {
    let date: Date
    @ObservedObject var taskStore: TaskStore
    @ObservedObject var remindersStore: RemindersStore
    @ObservedObject var cloudSync: CloudSyncManager
    @Binding var focusedPriority: Task.Priority?
    @Binding var isShowingDuePicker: Bool
    let onFocusTask: (Task) -> Void
    let onOpenSettings: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    @State private var highInput = ""
    @State private var mediumInput = ""
    @State private var lowInput = ""
    @State private var editingTaskID: UUID? = nil
    @State private var refocusTaskID: UUID? = nil
    @State private var showDuePicker = false
    @State private var dueDateTargetID: UUID? = nil
    @State private var pendingDueDate = Date()
    @State private var pendingDueTimeEnabled = false
    @State private var pendingNewTaskDueDate: Date? = nil
    @State private var pendingNewTaskDueTimeEnabled = false
    @State private var showRepeatPicker = false
    @State private var repeatRuleTargetID: UUID? = nil
    @State private var pendingNewTaskRepeatRule: Task.RepeatRule? = nil
    @State private var activeAddPriority: Task.Priority? = nil
    @State private var pickerAddPriority: Task.Priority? = nil
    @State private var addFieldFocusPriority: Task.Priority? = nil
    @State private var lastAddPriority: Task.Priority? = nil
    @State private var keyboardHeight: CGFloat = 0
    @State private var dismissKeyboardToken = 0
    @State private var addFieldRefocusToken = 0
    @State private var keyboardObservers: [NSObjectProtocol] = []
    @State private var delayedDismissSuggestions: [UUID: TaskStore.SuggestionEntry] = [:]
    @State private var pullOffset: CGFloat = 0
    @State private var pullArmed = false
    @FocusState private var notesFocused: Bool
    @AppStorage("syncEnabled") private var syncEnabled = false
    @AppStorage(AppIconModel.storageKey) private var selectedAppIconRawValue = AppIcon.primary.rawValue

    struct SuggestionGroup: Identifiable {
        let id: String
        let message: String
        let entries: [TaskStore.SuggestionEntry]
    }

    var body: some View {
        mainContent
    }

    private var mainContent: some View {
        ZStack {
            backgroundGradient
                .ignoresSafeArea()

            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    todoContent(proxy: proxy)
                }
                .coordinateSpace(name: "todoScroll")
                .onPreferenceChange(PullOffsetKey.self) { value in
                    let offset = max(0, value)
                    pullOffset = offset
                    guard !cloudSync.isSyncing else { return }
                    if offset > 70 {
                        pullArmed = true
                    } else if pullArmed && offset < 5 {
                        pullArmed = false
                        cloudSync.syncNow()
                    }
                }
                .onChange(of: activeAddPriority) { _, newValue in
                    guard let priority = newValue else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                        withAnimation(.easeOut(duration: 0.2)) {
                            proxy.scrollTo(addFieldID(for: priority), anchor: .center)
                        }
                    }
                }
                .onChange(of: keyboardHeight) { _, newValue in
                    guard newValue > 0 else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                        withAnimation(.easeOut(duration: 0.2)) {
                            if notesFocused {
                                proxy.scrollTo("todo-notes", anchor: .center)
                            } else if let priority = activeAddPriority {
                                proxy.scrollTo(addFieldID(for: priority), anchor: .center)
                            }
                        }
                    }
                }
                .onChange(of: notesFocused) { _, isFocused in
                    guard isFocused else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                        withAnimation(.easeOut(duration: 0.25)) {
                            proxy.scrollTo("todo-notes", anchor: .center)
                        }
                    }
                }
            }
        }
        .overlay(alignment: .bottom) {
            if editingTaskID != nil || activeAddPriority != nil {
                HStack(spacing: 10) {
                    DueDatePill(label: dueDatePillLabel, systemImage: dueDatePillIcon) {
                        handleDuePillTap()
                    }

                    DueDatePill(label: repeatRulePillLabel, systemImage: repeatRulePillIcon) {
                        handleRepeatPillTap()
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, max(16, keyboardHeight + 12))
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .overlay(alignment: .bottom) {
            if notesFocused {
                HStack {
                    Spacer()

                    DueDatePill(label: "Done", systemImage: "keyboard.chevron.compact.down") {
                        notesFocused = false
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, max(16, keyboardHeight + 12))
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .overlay(alignment: .bottom) {
            if showDuePicker {
                DueDatePickerCard(
                    date: $pendingDueDate,
                    includesTime: $pendingDueTimeEnabled,
                    onDone: {
                        let resolvedDueDate = resolvedPendingDueDate()
                        if let targetID = dueDateTargetID {
                            taskStore.updateDueDate(
                                for: targetID,
                                on: date,
                                dueDate: resolvedDueDate,
                                dueTimeEnabled: pendingDueTimeEnabled
                            )
                            editingTaskID = targetID
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                                refocusTaskID = targetID
                            }
                        } else {
                            pendingNewTaskDueDate = resolvedDueDate
                            pendingNewTaskDueTimeEnabled = pendingDueTimeEnabled
                            lastAddPriority = pickerAddPriority
                            activeAddPriority = pickerAddPriority
                            addFieldFocusPriority = pickerAddPriority
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                                addFieldRefocusToken += 1
                            }
                        }
                        showDuePicker = false
                        isShowingDuePicker = false
                        pickerAddPriority = nil
                        dueDateTargetID = nil
                    },
                    onCancel: {
                        if let targetID = dueDateTargetID {
                            editingTaskID = targetID
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                                refocusTaskID = targetID
                            }
                        } else {
                            lastAddPriority = pickerAddPriority
                            activeAddPriority = pickerAddPriority
                            addFieldFocusPriority = pickerAddPriority
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                                addFieldRefocusToken += 1
                            }
                        }
                        showDuePicker = false
                        isShowingDuePicker = false
                        pickerAddPriority = nil
                        dueDateTargetID = nil
                    }
                )
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .zIndex(5)
            }
        }
        .overlay(alignment: .bottom) {
            if showRepeatPicker {
                RepeatRulePickerCard(
                    selectedRule: currentRepeatRule,
                    onSelect: { rule in
                        if let targetID = repeatRuleTargetID {
                            taskStore.updateRepeatRule(for: targetID, on: date, repeatRule: rule)
                            editingTaskID = targetID
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                                refocusTaskID = targetID
                            }
                        } else {
                            pendingNewTaskRepeatRule = rule
                            lastAddPriority = pickerAddPriority
                            activeAddPriority = pickerAddPriority
                            addFieldFocusPriority = pickerAddPriority
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                                addFieldRefocusToken += 1
                            }
                        }
                        showRepeatPicker = false
                        isShowingDuePicker = false
                        pickerAddPriority = nil
                        repeatRuleTargetID = nil
                    },
                    onCancel: {
                        if let targetID = repeatRuleTargetID {
                            editingTaskID = targetID
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                                refocusTaskID = targetID
                            }
                        } else {
                            lastAddPriority = pickerAddPriority
                            activeAddPriority = pickerAddPriority
                            addFieldFocusPriority = pickerAddPriority
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                                addFieldRefocusToken += 1
                            }
                        }
                        showRepeatPicker = false
                        isShowingDuePicker = false
                        pickerAddPriority = nil
                        repeatRuleTargetID = nil
                    }
                )
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .zIndex(5)
            }
        }
        .onAppear {
            taskStore.carryOverIfNeeded(to: date)
            startObservingKeyboard()
        }
        .onChange(of: date) { _, newValue in
            taskStore.carryOverIfNeeded(to: newValue)
        }
        .onDisappear {
            stopObservingKeyboard()
        }
        .onChange(of: focusedPriority) { _, newValue in
            guard newValue != nil else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                focusedPriority = nil
            }
        }
        .onChange(of: refocusTaskID) { _, newValue in
            guard newValue != nil else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                refocusTaskID = nil
            }
        }
        .onChange(of: addFieldFocusPriority) { _, newValue in
            guard newValue != nil else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                addFieldFocusPriority = nil
            }
        }

    }

    private func todoContent(proxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            GeometryReader { geo in
                Color.clear
                    .preference(key: PullOffsetKey.self, value: geo.frame(in: .named("todoScroll")).minY)
            }
            .frame(height: 0)

            if pullOffset > 0 || pullArmed {
                PullToSyncHeader(
                    pullOffset: pullOffset,
                    isSyncing: cloudSync.isSyncing,
                    isArmed: pullArmed
                )
            }

            TodoHeader(
                date: date,
                showsSync: syncEnabled,
                isSyncing: cloudSync.isSyncing,
                onSync: {
                    cloudSync.syncNow()
                },
                onOpenSettings: onOpenSettings
            )

            if !currentSuggestionGroups.isEmpty {
                ForEach(currentSuggestionGroups) { group in
                    SuggestionGroupCard(
                        group: group,
                        onToggle: { entry in
                            taskStore.toggle(entry.task, on: date)
                            holdSuggestion(entry)
                        },
                        onDismiss: {
                            dismissSuggestionGroup(group, on: date)
                        },
                        onEdit: { task, newTitle in
                            guard task.reminderID == nil else { return }
                            taskStore.updateTitle(for: task.id, on: date, title: newTitle)
                        },
                        onDelete: { task in
                            guard task.reminderID == nil else { return }
                            taskStore.delete(task, on: date)
                        },
                        onMove: { task, priority in
                            guard task.reminderID == nil else { return }
                            taskStore.move(task.id, on: date, to: priority)
                        },
                        onBeginEdit: { task in
                            guard task.reminderID == nil else { return }
                            editingTaskID = task.id
                            pendingDueDate = task.dueDate ?? Date()
                            pendingDueTimeEnabled = task.dueTimeEnabled
                        },
                        onEndEdit: {
                            editingTaskID = nil
                        },
                        onFocusTask: onFocusTask,
                        refocusTaskID: refocusTaskID,
                        focusedTaskID: editingTaskID,
                        dismissKeyboardToken: dismissKeyboardToken
                    )
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }

            TaskListPill(
            title: "High priority",
            tasks: taskStore.tasks(for: date, priority: .high),
            icon: "exclamationmark.circle.fill",
            color: Task.Priority.high.themeColor,
            inputText: $highInput,
            onAdd: { text in
                taskStore.addTask(text, priority: .high, date: date, dueDate: pendingNewTaskDueDate, dueTimeEnabled: pendingNewTaskDueTimeEnabled, repeatRule: pendingNewTaskRepeatRule)
                pendingNewTaskDueDate = nil
                pendingNewTaskDueTimeEnabled = false
                pendingNewTaskRepeatRule = nil
                activeAddPriority = nil
            },
            isFocused: focusedPriority == .high || addFieldFocusPriority == .high,
            onToggle: { task in
                handleToggle(task)
            },
            onEdit: { task, newTitle in
                guard task.reminderID == nil else { return }
                taskStore.updateTitle(for: task.id, on: date, title: newTitle)
            },
            onDelete: { task in
                guard task.reminderID == nil else { return }
                taskStore.delete(task, on: date)
            },
            onMove: { task, priority in
                guard task.reminderID == nil else { return }
                taskStore.move(task.id, on: date, to: priority)
            },
            onBeginEdit: { task in
                guard task.reminderID == nil else { return }
                editingTaskID = task.id
                pendingDueDate = task.dueDate ?? Date()
                pendingDueTimeEnabled = task.dueTimeEnabled
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("add-high", anchor: .bottom)
                }
            },
            onEndEdit: {
                editingTaskID = nil
            },
            onFocusTask: onFocusTask,
            onAddFocusChange: { isFocused in
                if isFocused {
                    activeAddPriority = .high
                    lastAddPriority = .high
                    pendingDueDate = pendingNewTaskDueDate ?? Date()
                    pendingDueTimeEnabled = pendingNewTaskDueTimeEnabled
                    withAnimation(.easeOut(duration: 0.2)) {
                        proxy.scrollTo("add-high", anchor: .bottom)
                    }
                } else if activeAddPriority == .high {
                    activeAddPriority = nil
                }
            },
            refocusTaskID: refocusTaskID,
            focusedTaskID: editingTaskID,
            dismissKeyboardToken: dismissKeyboardToken,
            addDismissKeyboardToken: dismissKeyboardToken,
            addFieldRefocusToken: addFieldRefocusToken,
            shouldRefocusAddField: lastAddPriority == .high,
            addFieldScrollID: "add-high"
        )

        TaskListPill(
                        title: "Medium priority",
                        tasks: taskStore.tasks(for: date, priority: .important),
                        icon: "bolt.circle.fill",
                        color: Task.Priority.important.themeColor,
                        inputText: $mediumInput,
                        onAdd: { text in
                            taskStore.addTask(text, priority: .important, date: date, dueDate: pendingNewTaskDueDate, dueTimeEnabled: pendingNewTaskDueTimeEnabled, repeatRule: pendingNewTaskRepeatRule)
                            pendingNewTaskDueDate = nil
                            pendingNewTaskDueTimeEnabled = false
                            pendingNewTaskRepeatRule = nil
                            activeAddPriority = nil
                        },
                        isFocused: focusedPriority == .important || addFieldFocusPriority == .important,
                        onToggle: { task in
                            handleToggle(task)
                        },
                        onEdit: { task, newTitle in
                            guard task.reminderID == nil else { return }
                            taskStore.updateTitle(for: task.id, on: date, title: newTitle)
                        },
                        onDelete: { task in
                            guard task.reminderID == nil else { return }
                            taskStore.delete(task, on: date)
                        },
                        onMove: { task, priority in
                            guard task.reminderID == nil else { return }
                            taskStore.move(task.id, on: date, to: priority)
                        },
                        onBeginEdit: { task in
                            guard task.reminderID == nil else { return }
                            editingTaskID = task.id
                            pendingDueDate = task.dueDate ?? Date()
                            pendingDueTimeEnabled = task.dueTimeEnabled
                            withAnimation(.easeOut(duration: 0.2)) {
                                proxy.scrollTo("add-medium", anchor: .bottom)
                            }
                        },
                        onEndEdit: {
                            editingTaskID = nil
                        },
                        onFocusTask: onFocusTask,
                        onAddFocusChange: { isFocused in
                            if isFocused {
                                activeAddPriority = .important
                                lastAddPriority = .important
                                pendingDueDate = pendingNewTaskDueDate ?? Date()
                                pendingDueTimeEnabled = pendingNewTaskDueTimeEnabled
                                withAnimation(.easeOut(duration: 0.2)) {
                                    proxy.scrollTo("add-medium", anchor: .bottom)
                                }
                            } else if activeAddPriority == .important {
                                activeAddPriority = nil
                            }
                        },
                        refocusTaskID: refocusTaskID,
                        focusedTaskID: editingTaskID,
                        dismissKeyboardToken: dismissKeyboardToken,
                        addDismissKeyboardToken: dismissKeyboardToken,
                        addFieldRefocusToken: addFieldRefocusToken,
                        shouldRefocusAddField: lastAddPriority == .important,
                        addFieldScrollID: "add-medium"
                    )

                        TaskListPill(
                        title: "Low priority",
                        tasks: taskStore.tasks(for: date, priority: .nice),
                        icon: "leaf.circle.fill",
                        color: Task.Priority.nice.themeColor,
                        inputText: $lowInput,
                        onAdd: { text in
                            taskStore.addTask(text, priority: .nice, date: date, dueDate: pendingNewTaskDueDate, dueTimeEnabled: pendingNewTaskDueTimeEnabled, repeatRule: pendingNewTaskRepeatRule)
                            pendingNewTaskDueDate = nil
                            pendingNewTaskDueTimeEnabled = false
                            pendingNewTaskRepeatRule = nil
                            activeAddPriority = nil
                        },
                        isFocused: focusedPriority == .nice || addFieldFocusPriority == .nice,
                        onToggle: { task in
                            handleToggle(task)
                        },
                        onEdit: { task, newTitle in
                            guard task.reminderID == nil else { return }
                            taskStore.updateTitle(for: task.id, on: date, title: newTitle)
                        },
                        onDelete: { task in
                            guard task.reminderID == nil else { return }
                            taskStore.delete(task, on: date)
                        },
                        onMove: { task, priority in
                            guard task.reminderID == nil else { return }
                            taskStore.move(task.id, on: date, to: priority)
                        },
                        onBeginEdit: { task in
                            guard task.reminderID == nil else { return }
                            editingTaskID = task.id
                            pendingDueDate = task.dueDate ?? Date()
                            pendingDueTimeEnabled = task.dueTimeEnabled
                            withAnimation(.easeOut(duration: 0.2)) {
                                proxy.scrollTo("add-low", anchor: .bottom)
                            }
                        },
                        onEndEdit: {
                            editingTaskID = nil
                        },
                        onFocusTask: onFocusTask,
                        onAddFocusChange: { isFocused in
                            if isFocused {
                                activeAddPriority = .nice
                                lastAddPriority = .nice
                                pendingDueDate = pendingNewTaskDueDate ?? Date()
                                pendingDueTimeEnabled = pendingNewTaskDueTimeEnabled
                                withAnimation(.easeOut(duration: 0.2)) {
                                    proxy.scrollTo("add-low", anchor: .bottom)
                                }
                            } else if activeAddPriority == .nice {
                                activeAddPriority = nil
                            }
                        },
                        refocusTaskID: refocusTaskID,
                        focusedTaskID: editingTaskID,
                        dismissKeyboardToken: dismissKeyboardToken,
                        addDismissKeyboardToken: dismissKeyboardToken,
                        addFieldRefocusToken: addFieldRefocusToken,
                        shouldRefocusAddField: lastAddPriority == .nice,
                        addFieldScrollID: "add-low"
                    )

                    NotesCard(
                        text: dailyNoteBinding,
                        notesFocus: $notesFocused
                    )
                    .id("todo-notes")
                }
                .padding(.horizontal, 20)
                .padding(.bottom, max(40, keyboardHeight + 120))
                .safeAreaPadding(.top, 24)
                .animation(.easeInOut(duration: 0.25), value: currentSuggestionGroups.count)
                .animation(.easeOut(duration: 0.2), value: keyboardHeight)
            }
    private var currentSuggestionGroups: [SuggestionGroup] {
        suggestionGroups(for: date)
    }

    private var dailyNoteBinding: Binding<String> {
        Binding(
            get: { taskStore.noteText(for: date) },
            set: { taskStore.updateNoteText($0, on: date) }
        )
    }

    private var backgroundGradient: LinearGradient {
        AppIcon.current(from: selectedAppIconRawValue).themePalette.gradient(for: colorScheme)
    }

    private var dueDatePillLabel: String {
        if let targetID = editingTaskID,
           let task = taskForID(targetID),
           let dueDate = task.dueDate {
            return dueLabel(for: dueDate, includesTime: task.dueTimeEnabled)
        }
        if let pending = pendingNewTaskDueDate {
            return dueLabel(for: pending, includesTime: pendingNewTaskDueTimeEnabled)
        }
        return "Set due date"
    }

    private var dueDatePillIcon: String {
        currentDueDate != nil ? "trash" : "calendar.badge.clock"
    }

    private var repeatRulePillLabel: String {
        currentRepeatRule?.shortTitle ?? "Repeat"
    }

    private var repeatRulePillIcon: String {
        currentRepeatRule != nil ? "trash" : "repeat"
    }

    private var currentDueDate: Date? {
        if let targetID = editingTaskID,
           let task = taskForID(targetID) {
            return task.dueDate
        }
        return pendingNewTaskDueDate
    }

    private var currentRepeatRule: Task.RepeatRule? {
        if let targetID = editingTaskID,
           let task = taskForID(targetID) {
            return task.repeatRule
        }
        return pendingNewTaskRepeatRule
    }

    private func taskForID(_ id: UUID) -> Task? {
        let tasks = taskStore.tasks(for: date, priority: .high)
            + taskStore.tasks(for: date, priority: .important)
            + taskStore.tasks(for: date, priority: .nice)
        return tasks.first(where: { $0.id == id })
    }

    private func addFieldID(for priority: Task.Priority) -> String {
        switch priority {
        case .high: return "add-high"
        case .important: return "add-medium"
        case .nice: return "add-low"
        }
    }

    private func handleDuePillTap() {
        if currentDueDate != nil {
            clearDueSelection()
            return
        }
        pendingDueDate = currentDueDate ?? pendingNewTaskDueDate ?? Date()
        pendingDueTimeEnabled = currentDueTimeEnabled
        dueDateTargetID = editingTaskID
        pickerAddPriority = activeAddPriority
        lastAddPriority = activeAddPriority
        showDuePicker = true
        showRepeatPicker = false
        isShowingDuePicker = true
        dismissKeyboardToken += 1
    }

    private func handleRepeatPillTap() {
        if currentRepeatRule != nil {
            clearRepeatSelection()
            return
        }
        repeatRuleTargetID = editingTaskID
        pickerAddPriority = activeAddPriority
        lastAddPriority = activeAddPriority
        showRepeatPicker = true
        showDuePicker = false
        isShowingDuePicker = true
        dismissKeyboardToken += 1
    }

    private func clearDueSelection() {
        if let targetID = editingTaskID {
            taskStore.updateDueDate(for: targetID, on: date, dueDate: nil, dueTimeEnabled: false)
            editingTaskID = targetID
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                refocusTaskID = targetID
            }
        } else {
            pendingNewTaskDueDate = nil
            pendingNewTaskDueTimeEnabled = false
            addFieldFocusPriority = activeAddPriority
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                addFieldRefocusToken += 1
            }
        }
    }

    private var currentDueTimeEnabled: Bool {
        if let targetID = editingTaskID,
           let task = taskForID(targetID) {
            return task.dueTimeEnabled
        }
        return pendingNewTaskDueTimeEnabled
    }

    private func resolvedPendingDueDate() -> Date {
        let calendar = Calendar.current
        if pendingDueTimeEnabled {
            return pendingDueDate
        }
        return calendar.startOfDay(for: pendingDueDate)
    }

    private func dueLabel(for date: Date, includesTime: Bool) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = includesTime ? "MMM d, HH:mm" : "MMM d"
        return formatter.string(from: date)
    }

    private func clearRepeatSelection() {
        if let targetID = editingTaskID {
            taskStore.updateRepeatRule(for: targetID, on: date, repeatRule: nil)
            editingTaskID = targetID
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                refocusTaskID = targetID
            }
        } else {
            pendingNewTaskRepeatRule = nil
            addFieldFocusPriority = activeAddPriority
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                addFieldRefocusToken += 1
            }
        }
    }

    private func suggestionEntries(for date: Date) -> [TaskStore.SuggestionEntry] {
        let live = taskStore.suggestionEntries(for: date)
        let delayed = delayedDismissSuggestions.values
        let combined = Array(live) + delayed
        let unique = Dictionary(grouping: combined, by: { $0.task.id }).compactMap { $0.value.first }
        let filtered = unique.filter { entry in
            if let editingTaskID, entry.task.id == editingTaskID { return false }
            if let refocusTaskID, entry.task.id == refocusTaskID { return false }
            return true
        }
        return filtered.sorted { lhs, rhs in
            lhs.task.createdAt < rhs.task.createdAt
        }
    }

    private func suggestionGroups(for date: Date) -> [SuggestionGroup] {
        let entries = suggestionEntries(for: date)
        let grouped = Dictionary(grouping: entries, by: \.message)
        return grouped
            .map { message, entries in
                let sortedEntries = entries.sorted { $0.task.createdAt < $1.task.createdAt }
                return SuggestionGroup(
                    id: message,
                    message: message,
                    entries: sortedEntries
                )
            }
            .sorted { lhs, rhs in
                lhs.entries.first?.task.createdAt ?? .distantFuture < rhs.entries.first?.task.createdAt ?? .distantFuture
            }
    }

    private func holdSuggestion(_ entry: TaskStore.SuggestionEntry) {
        guard delayedDismissSuggestions[entry.task.id] == nil else { return }
        let task = Task(
            id: entry.task.id,
            title: entry.task.title,
            priority: entry.task.priority,
            isCompleted: true,
            date: entry.task.date,
            isCarriedOver: entry.task.isCarriedOver,
            createdAt: entry.task.createdAt,
            dueDate: entry.task.dueDate,
            repeatRule: entry.task.repeatRule,
            repeatAnchorDate: entry.task.repeatAnchorDate,
            recurrenceID: entry.task.recurrenceID,
            lineageID: entry.task.lineageID
        )
        let completedEntry = TaskStore.SuggestionEntry(task: task, message: entry.message)
        delayedDismissSuggestions[entry.task.id] = completedEntry
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            withAnimation(.easeInOut(duration: 0.25)) {
                delayedDismissSuggestions[entry.task.id] = nil
            }
        }
    }

    private func dismissSuggestion(_ entry: TaskStore.SuggestionEntry, on date: Date) {
        taskStore.dismissSuggestion(entry.task.id, on: date)
        delayedDismissSuggestions[entry.task.id] = nil
    }

    private func dismissSuggestionGroup(_ group: SuggestionGroup, on date: Date) {
        for entry in group.entries {
            dismissSuggestion(entry, on: date)
        }
    }

    private func handleToggle(_ task: Task) {
        if task.reminderID != nil {
            remindersStore.toggleCompletion(for: task)
        } else {
            taskStore.toggle(task, on: date)
        }
        let currentSuggestions = suggestionEntries(for: date)
        if currentSuggestions.contains(where: { $0.task.id == task.id }) {
            let entry = TaskStore.SuggestionEntry(task: task, message: "")
            holdSuggestion(entry)
        }
    }

    private func startObservingKeyboard() {
        let willShow = NotificationCenter.default.addObserver(forName: UIResponder.keyboardWillShowNotification, object: nil, queue: .main) { notification in
            guard let frame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
            keyboardHeight = frame.height
        }
        let willHide = NotificationCenter.default.addObserver(forName: UIResponder.keyboardWillHideNotification, object: nil, queue: .main) { _ in
            keyboardHeight = 0
        }
        keyboardObservers = [willShow, willHide]
    }

    private func stopObservingKeyboard() {
        keyboardObservers.forEach { NotificationCenter.default.removeObserver($0) }
        keyboardObservers.removeAll()
    }
}

private struct DueDatePill: View {
    let label: String
    let systemImage: String
    let action: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: systemImage)
                    .font(.system(size: 14, weight: .semibold))
                Text(label)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(
                Capsule(style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay(
                        Capsule(style: .continuous)
                            .stroke(Color.white.opacity(colorScheme == .dark ? 0.2 : 0.35), lineWidth: 1)
                    )
            )
            .glassEffect(.regular, in: .capsule)
        }
        .buttonStyle(.plain)
    }
}

private struct DueDatePickerCard: View {
    @Binding var date: Date
    @Binding var includesTime: Bool
    let onDone: () -> Void
    let onCancel: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 14) {
            DatePicker("", selection: $date, displayedComponents: [.date])
                .datePickerStyle(.graphical)
                .labelsHidden()

            Button {
                includesTime.toggle()
            } label: {
                HStack(spacing: 12) {
                    Label("Set time", systemImage: "clock")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(.primary)

                    Spacer()

                    ZStack(alignment: includesTime ? .trailing : .leading) {
                        Capsule(style: .continuous)
                            .fill(includesTime ? Color.blue.opacity(0.9) : Color.white.opacity(colorScheme == .dark ? 0.14 : 0.7))
                            .frame(width: 52, height: 32)

                        Circle()
                            .fill(.white)
                            .frame(width: 26, height: 26)
                            .padding(3)
                            .shadow(color: Color.black.opacity(0.12), radius: 4, y: 1)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.white.opacity(colorScheme == .dark ? 0.08 : 0.55))
                )
                .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)

            if includesTime {
                DatePicker("", selection: $date, displayedComponents: [.hourAndMinute])
                    .datePickerStyle(.wheel)
                    .labelsHidden()
                    .frame(height: 140)
                    .clipped()
            }

            HStack(spacing: 12) {
                Button(action: onCancel) {
                    Text("Cancel")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .contentShape(Capsule(style: .continuous))
                        .background(
                            Capsule(style: .continuous)
                                .fill(Color.white.opacity(colorScheme == .dark ? 0.16 : 0.6))
                        )
                }
                .buttonStyle(.plain)

                Button(action: onDone) {
                    Text("Done")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .contentShape(Capsule(style: .continuous))
                        .background(
                            Capsule(style: .continuous)
                                .fill(Color.blue.opacity(0.9))
                        )
                        .foregroundColor(.white)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(Color.white.opacity(colorScheme == .dark ? 0.2 : 0.35), lineWidth: 1)
                )
        )
        .glassEffect(.regular, in: .rect(cornerRadius: 20))
    }
}

private struct RepeatRulePickerCard: View {
    let selectedRule: Task.RepeatRule?
    let onSelect: (Task.RepeatRule) -> Void
    let onCancel: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    @State private var draftRule: Task.RepeatRule = .daily

    var body: some View {
        VStack(spacing: 14) {
            Text("Repeat")
                .font(.system(size: 16, weight: .semibold, design: .rounded))

            Picker("Repeat", selection: $draftRule) {
                ForEach(Task.RepeatRule.allCases, id: \.self) { rule in
                    Text(rule.title).tag(rule)
                }
            }
            .pickerStyle(.wheel)
            .frame(height: 140)
            .clipped()

            HStack(spacing: 12) {
                Button("Cancel", action: onCancel)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(
                        Capsule(style: .continuous)
                            .fill(Color.white.opacity(colorScheme == .dark ? 0.16 : 0.6))
                    )

                Button("Done") {
                    onSelect(draftRule)
                }
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(
                    Capsule(style: .continuous)
                        .fill(Color.blue.opacity(0.9))
                )
                .foregroundColor(.white)
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(Color.white.opacity(colorScheme == .dark ? 0.2 : 0.35), lineWidth: 1)
                )
        )
        .glassEffect(.regular, in: .rect(cornerRadius: 20))
        .onAppear {
            draftRule = selectedRule ?? .daily
        }
    }
}

private struct SuggestionGroupCard: View {
    let group: TodoHomeView.SuggestionGroup
    let onToggle: (TaskStore.SuggestionEntry) -> Void
    let onDismiss: () -> Void
    let onEdit: (Task, String) -> Void
    let onDelete: (Task) -> Void
    let onMove: (Task, Task.Priority) -> Void
    let onBeginEdit: (Task) -> Void
    let onEndEdit: () -> Void
    let onFocusTask: (Task) -> Void
    let refocusTaskID: UUID?
    let focusedTaskID: UUID?
    let dismissKeyboardToken: Int

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "bell.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.orange)
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Task suggestion")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                    Text(groupedMessage)
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }

            ForEach(group.entries, id: \.task.id) { entry in
                TaskRow(
                    task: entry.task,
                    onToggle: { onToggle(entry) },
                    onEdit: onEdit,
                    onDelete: onDelete,
                    onMove: onMove,
                    onBeginEdit: { onBeginEdit(entry.task) },
                    onEndEdit: onEndEdit,
                    onFocusTask: { onFocusTask(entry.task) },
                    refocusTaskID: refocusTaskID,
                    focusedTaskID: focusedTaskID,
                    dismissKeyboardToken: dismissKeyboardToken
                )

                if entry.task.id != group.entries.last?.task.id {
                    Divider()
                        .overlay(Color.white.opacity(colorScheme == .dark ? 0.08 : 0.18))
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(Color.white.opacity(colorScheme == .dark ? 0.2 : 0.35), lineWidth: 1)
                )
        )
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
    }

    private var groupedMessage: String {
        guard group.entries.count > 1 else { return group.message }
        if group.message.localizedCaseInsensitiveContains("overdue") {
            return "These tasks are overdue. Would you like to do them now?"
        }
        return "These tasks have been pending for over a week. Would you like to do them now?"
    }
}

private struct TodoHeader: View {
    let date: Date
    let showsSync: Bool
    let isSyncing: Bool
    let onSync: () -> Void
    let onOpenSettings: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 6) {
                Text(greeting)
                    .font(.system(size: 26, weight: .semibold, design: .rounded))

                TimelineView(.periodic(from: .now, by: 60)) { context in
                    Text(dateLine(for: context.date))
                        .font(.system(size: 16, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer()

            Button(action: onOpenSettings) {
                Image(systemName: "gearshape")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 42, height: 42)
                    .background(
                        Circle()
                            .fill(Color.white.opacity(colorScheme == .dark ? 0.12 : 0.72))
                            .overlay(
                                Circle()
                                    .stroke(Color.white.opacity(colorScheme == .dark ? 0.18 : 0.5), lineWidth: 1)
                            )
                    )
                    .glassEffect(.regular, in: .circle)
                    .contentShape(Circle())
            }
            .buttonStyle(PressButtonStyle())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 6)
        .overlay(alignment: .topTrailing) {
            if showsSync {
                syncButton
                    .padding(.trailing, 52)
            }
        }
    }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return "Good morning"
        case 12..<17: return "Good afternoon"
        case 17..<22: return "Good evening"
        default: return "Good night"
        }
    }

    private func dateLine(for now: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEE, MMM d • h:mm a"
        return formatter.string(from: now)
    }

    private var syncButton: some View {
        Button(action: onSync) {
            HStack(spacing: 6) {
                if isSyncing {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .scaleEffect(0.7)
                } else {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: 12, weight: .semibold))
                }
                Text(isSyncing ? "Syncing" : "Sync")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                Capsule(style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay(
                        Capsule(style: .continuous)
                            .stroke(Color.white.opacity(colorScheme == .dark ? 0.2 : 0.35), lineWidth: 1)
                    )
            )
            .glassEffect(.regular, in: .capsule)
        }
        .buttonStyle(.plain)
        .disabled(isSyncing)
    }
}

private struct AddTaskField: View {
    let placeholder: String
    @Binding var text: String
    let onAdd: (String) -> Void
    let accent: Color
    let shouldFocus: Bool
    let shouldRefocus: Bool
    let onFocusChange: (Bool) -> Void
    let dismissKeyboardToken: Int
    let refocusToken: Int
    @Environment(\.colorScheme) private var colorScheme

    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "plus.circle.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(isFocused ? accent : Color.secondary.opacity(0.5))

            TextField(placeholder, text: $text)
                .font(.system(size: 15, weight: .medium, design: .rounded))
                .textFieldStyle(.plain)
                .focused($isFocused)
                .submitLabel(.done)
                .onSubmit(addTask)

            if !text.isEmpty {
                Button(action: addTask) {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(accent)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.white.opacity(colorScheme == .dark ? 0.08 : 0.7))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(accent.opacity(isFocused ? 0.7 : 0.2), lineWidth: 1)
        )
        .glassEffect(.regular, in: .rect(cornerRadius: 16))
        .onChange(of: shouldFocus) { _, newValue in
            if newValue {
                isFocused = true
            }
        }
        .onChange(of: dismissKeyboardToken) { _, _ in
            isFocused = false
        }
        .onChange(of: refocusToken) { _, _ in
            guard shouldRefocus else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                isFocused = true
            }
        }
        .onChange(of: isFocused) { _, newValue in
            onFocusChange(newValue)
        }
    }

    private func addTask() {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        onAdd(trimmed)
        text = ""
    }
}

private struct TaskListPill: View {
    let title: String
    let tasks: [Task]
    let icon: String
    let color: Color
    @Binding var inputText: String
    let onAdd: (String) -> Void
    let isFocused: Bool
    let onToggle: (Task) -> Void
    let onEdit: (Task, String) -> Void
    let onDelete: (Task) -> Void
    let onMove: (Task, Task.Priority) -> Void
    let onBeginEdit: (Task) -> Void
    let onEndEdit: () -> Void
    let onFocusTask: (Task) -> Void
    let onAddFocusChange: (Bool) -> Void
    let refocusTaskID: UUID?
    let focusedTaskID: UUID?
    let dismissKeyboardToken: Int
    let addDismissKeyboardToken: Int
    let addFieldRefocusToken: Int
    let shouldRefocusAddField: Bool
    let addFieldScrollID: String

    @State private var isExpanded = true
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(color)

                Text(title)
                    .font(.system(size: 18, weight: .semibold, design: .rounded))

                Spacer()

                if !tasks.isEmpty {
                    Text("\(tasks.count)")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(
                            Capsule(style: .continuous)
                                .fill(Color.white.opacity(colorScheme == .dark ? 0.12 : 0.5))
                        )
                }

                Button(action: { withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { isExpanded.toggle() } }) {
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
            }

            if isExpanded {
                VStack(spacing: 10) {
                    ForEach(tasks) { task in
                        TaskRow(
                            task: task,
                            onToggle: { onToggle(task) },
                            onEdit: onEdit,
                            onDelete: onDelete,
                            onMove: onMove,
                            onBeginEdit: { onBeginEdit(task) },
                            onEndEdit: onEndEdit,
                            onFocusTask: { onFocusTask(task) },
                            refocusTaskID: refocusTaskID,
                            focusedTaskID: focusedTaskID,
                            dismissKeyboardToken: dismissKeyboardToken
                        )
                    }

                    AddTaskField(
                        placeholder: "Add task",
                        text: $inputText,
                        onAdd: onAdd,
                        accent: color,
                        shouldFocus: isFocused,
                        shouldRefocus: shouldRefocusAddField,
                        onFocusChange: onAddFocusChange,
                        dismissKeyboardToken: addDismissKeyboardToken,
                        refocusToken: addFieldRefocusToken
                    )
                    .id(addFieldScrollID)
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(Color.white.opacity(colorScheme == .dark ? 0.2 : 0.35), lineWidth: 1)
                )
        )
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
    }
}

private struct TaskRow: View {
    let task: Task
    let onToggle: () -> Void
    let onEdit: (Task, String) -> Void
    let onDelete: (Task) -> Void
    let onMove: (Task, Task.Priority) -> Void
    let onBeginEdit: () -> Void
    let onEndEdit: () -> Void
    let onFocusTask: () -> Void
    let refocusTaskID: UUID?
    let focusedTaskID: UUID?
    let dismissKeyboardToken: Int

    @Environment(\.colorScheme) private var colorScheme
    @State private var isEditing = false
    @State private var tempTitle = ""
    @FocusState private var isFieldFocused: Bool

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Button(action: onToggle) {
                    Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(task.isCompleted ? Color.green : Color.secondary)
                }
                .buttonStyle(.plain)

                if isEditing {
                    TextField("Task", text: $tempTitle)
                        .font(.system(size: 16, weight: .medium, design: .rounded))
                        .textFieldStyle(.plain)
                        .focused($isFieldFocused)
                        .submitLabel(.done)
                        .onSubmit {
                            onEdit(task, tempTitle)
                            onEndEdit()
                            isEditing = false
                            isFieldFocused = false
                        }
                        .onAppear {
                            tempTitle = task.title
                        }
                } else {
                    Text(task.title)
                        .font(.system(size: 15, weight: .medium, design: .rounded))
                        .foregroundStyle(task.isCompleted ? .secondary : .primary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .layoutPriority(1)
                }

                if let dueDate = task.dueDate {
                    Text(taskDueLabel(for: dueDate))
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            Capsule(style: .continuous)
                                .fill(Color.white.opacity(colorScheme == .dark ? 0.1 : 0.6))
                        )
                        .fixedSize()
                }

                if !isEditing {
                    Menu {
                        Button("Edit") {
                            onBeginEdit()
                            isEditing = true
                            isFieldFocused = true
                        }
                        Button("Delete", role: .destructive) { onDelete(task) }
                        Menu("Move") {
                            Button("High") { onMove(task, .high) }
                            Button("Medium") { onMove(task, .important) }
                            Button("Low") { onMove(task, .nice) }
                        }
                        Button("Focus") { onFocusTask() }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(.primary)
                            .padding(.vertical, 4)
                    }
                    .menuStyle(.button)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.white.opacity(colorScheme == .dark ? 0.08 : 0.6))
        )
        .onChange(of: focusedTaskID) { _, newValue in
            guard newValue == task.id else { return }
            isEditing = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                isFieldFocused = true
            }
        }
        .onChange(of: refocusTaskID) { _, newValue in
            guard newValue == task.id else { return }
            isEditing = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                isFieldFocused = true
            }
        }
        .onChange(of: dismissKeyboardToken) { _, _ in
            guard focusedTaskID != task.id, refocusTaskID != task.id else { return }
            isFieldFocused = false
        }
    }

    private func taskDueLabel(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = task.dueTimeEnabled ? "MMM d, HH:mm" : "MMM d"
        return formatter.string(from: date)
    }

}

private struct PullOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }

}

private struct NotesHeightPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct NotesCard: View {
    @Binding var text: String
    let notesFocus: FocusState<Bool>.Binding
    @Environment(\.colorScheme) private var colorScheme
    @State private var measuredHeight: CGFloat = 88

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "note.text")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.secondary)

                Text("Notes")
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .foregroundStyle(.primary)

                Spacer()
            }

            ZStack(alignment: .topLeading) {
                if text.isEmpty {
                    Text("Add notes for today")
                        .font(.system(size: 15, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary.opacity(0.85))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 14)
                        .allowsHitTesting(false)
                }

                TextEditor(text: $text)
                    .focused(notesFocus)
                    .font(.system(size: 15, weight: .medium, design: .rounded))
                    .foregroundStyle(.primary)
                    .scrollContentBackground(.hidden)
                    .frame(height: editorHeight)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(Color.white.opacity(colorScheme == .dark ? 0.06 : 0.65))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(Color.white.opacity(colorScheme == .dark ? 0.12 : 0.5), lineWidth: 1)
                    )

                Text(measurementText)
                    .font(.system(size: 15, weight: .medium, design: .rounded))
                    .padding(.horizontal, 22)
                    .padding(.vertical, 20)
                    .opacity(0)
                    .background(
                        GeometryReader { proxy in
                            Color.clear.preference(key: NotesHeightPreferenceKey.self, value: proxy.size.height)
                        }
                    )
                    .allowsHitTesting(false)
            }
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Color.white.opacity(colorScheme == .dark ? 0.08 : 0.74))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .stroke(Color.white.opacity(colorScheme == .dark ? 0.12 : 0.52), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.18 : 0.06), radius: 18, x: 0, y: 10)
        .onPreferenceChange(NotesHeightPreferenceKey.self) { value in
            if value > 0 {
                measuredHeight = value
            }
        }
    }

    private var measurementText: String {
        let content = text.isEmpty ? " " : text
        return content + "\n"
    }

    private var editorHeight: CGFloat {
        min(max(measuredHeight, 88), 260)
    }
}

private struct PullToSyncHeader: View {
    let pullOffset: CGFloat
    let isSyncing: Bool
    let isArmed: Bool
    @Environment(\.colorScheme) private var colorScheme

    private let threshold: CGFloat = 70

    var body: some View {
        let progress = min(max(pullOffset / threshold, 0), 1)
        let height = max(0, min(pullOffset, 80))
        let isVisible = isSyncing || height > 0
        let label = isSyncing ? "Syncing…" : (isArmed ? "Release to sync" : "Pull to sync")

        VStack(spacing: 6) {
            if height > 18 {
                Text(label)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
            }

            ProgressView(value: isSyncing ? 1 : progress)
                .progressViewStyle(.linear)
                .tint(colorScheme == .dark ? .white : .black)
        }
        .frame(maxWidth: .infinity)
        .frame(height: isVisible ? height : 0)
        .opacity(isVisible ? 1 : 0)
        .animation(.easeInOut(duration: 0.2), value: isVisible)
    }
}

#Preview {
    TodoHomeView(
        date: Date(),
        taskStore: TaskStore(),
        remindersStore: RemindersStore(),
        cloudSync: CloudSyncManager(),
        focusedPriority: .constant(nil),
        isShowingDuePicker: .constant(false),
        onFocusTask: { _ in },
        onOpenSettings: {}
    )
    .padding()
}
