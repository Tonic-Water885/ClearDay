import WidgetKit
import SwiftUI
import AppIntents
import UIKit

struct ClearDayTasksWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSharedStore.tasksWidgetKind, provider: TasksProvider()) { entry in
            TasksWidgetView(entry: entry)
        }
        .configurationDisplayName("Tasks")
        .description("Check off tasks from your day.")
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

struct TasksEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetTaskSnapshot?
}

struct TasksProvider: TimelineProvider {
    func placeholder(in context: Context) -> TasksEntry {
        let sample = WidgetTaskSnapshot(
            date: Date(),
            tasks: [
                WidgetTask(id: UUID(), title: "Finish design", isCompleted: false, priority: "high", dueDate: nil),
                WidgetTask(id: UUID(), title: "Reply to client", isCompleted: false, priority: "important", dueDate: nil),
                WidgetTask(id: UUID(), title: "Refill water", isCompleted: false, priority: "nice", dueDate: nil)
            ]
        )
        return TasksEntry(date: Date(), snapshot: sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (TasksEntry) -> Void) {
        completion(TasksEntry(date: Date(), snapshot: WidgetSharedStore.readTaskSnapshot()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TasksEntry>) -> Void) {
        let entry = TasksEntry(date: Date(), snapshot: WidgetSharedStore.readTaskSnapshot())
        let nextRefresh = Date().addingTimeInterval(900)
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }
}

private struct TasksWidgetView: View {
    let entry: TasksEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryCircular:
            AccessoryCircularView(remainingCount: remainingCount)
        case .accessoryRectangular:
            AccessoryRectangularView(remainingCount: remainingCount, topTask: nextIncompleteTask)
        case .accessoryInline:
            AccessoryInlineView(remainingCount: remainingCount)
        case .systemLarge:
            largeContent
        case .systemMedium:
            mediumContent
        default:
            smallContent
        }
    }

    private var smallContent: some View {
        baseContainer {
            TaskListView(
                tasks: visibleTasks(limit: 5),
                date: entry.snapshot?.date ?? Date(),
                fontSize: 16,
                style: .plain,
                showsDueDate: false
            )
        }
        .widgetURL(URL(string: "clearday2://todos"))
    }

    private var mediumContent: some View {
        baseContainer {
            TaskListView(
                tasks: visibleTasks(limit: 9),
                date: entry.snapshot?.date ?? Date(),
                fontSize: 17,
                style: .plain,
                showsDueDate: true
            )
        }
        .widgetURL(URL(string: "clearday2://todos"))
    }

    private var largeContent: some View {
        baseContainer {
            TaskListView(
                tasks: visibleTasks(limit: 8),
                date: entry.snapshot?.date ?? Date(),
                fontSize: 17,
                style: .plain,
                showsDueDate: true
            )
        }
        .widgetURL(URL(string: "clearday2://todos"))
    }

    private func headerRow(title: String, subtitle: String) -> some View {
        HStack {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Color.green)
                Text(title)
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
            }

            Spacer()

            Text(subtitle)
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
        }
    }

    private func baseContainer<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(14)
    }

    private var tasks: [WidgetTask] {
        entry.snapshot?.tasks ?? []
    }

    private var sortedTasks: [WidgetTask] {
        tasks.sorted { lhs, rhs in
            if lhs.isCompleted != rhs.isCompleted {
                return !lhs.isCompleted
            }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
    }

    private func visibleTasks(limit: Int) -> [WidgetTask] {
        Array(sortedTasks.prefix(limit))
    }

    private func tasks(for priority: String) -> [WidgetTask] {
        sortedTasks.filter { $0.priority == priority }
    }

    private var remainingCount: Int {
        tasks.filter { !$0.isCompleted }.count
    }

    private var nextIncompleteTask: WidgetTask? {
        sortedTasks.first(where: { !$0.isCompleted })
    }
}

private struct TaskListView: View {
    enum Style {
        case plain
        case card
    }

    let tasks: [WidgetTask]
    let date: Date
    let fontSize: CGFloat
    let style: Style
    let showsDueDate: Bool

    var body: some View {
        if tasks.isEmpty {
            Text("No tasks today")
                .font(.system(size: fontSize, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
        } else {
            VStack(alignment: .leading, spacing: style == .plain ? 8 : 10) {
                ForEach(tasks) { task in
                    TaskRow(task: task, date: date, fontSize: fontSize, style: style, showsDueDate: showsDueDate)
                }
            }
        }
    }
}

private struct TaskSectionView: View {
    let title: String
    let icon: String
    let tint: Color
    let tasks: [WidgetTask]
    let date: Date
    let maxRows: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .foregroundStyle(tint)
                Text(title)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
            }

            if tasks.isEmpty {
                Text("Nothing here")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            } else {
                TaskListView(tasks: Array(tasks.prefix(maxRows)), date: date, fontSize: 15, style: .card, showsDueDate: true)
            }
        }
    }
}

private struct TaskRow: View {
    let task: WidgetTask
    let date: Date
    let fontSize: CGFloat
    let style: TaskListView.Style
    let showsDueDate: Bool
    private let dueDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "d MMM"
        return formatter
    }()

    var body: some View {
        HStack(spacing: 10) {
            Button(intent: ToggleTaskIntent(taskID: task.id.uuidString, date: date)) {
                Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(task.isCompleted ? Color.green : Color.gray)
            }
            .buttonStyle(.plain)

            Text(task.title)
                .lineLimit(1)
                .font(.system(size: fontSize, weight: .medium, design: .rounded))
                .foregroundStyle(task.isCompleted ? .secondary : .primary)
                .frame(maxWidth: .infinity, alignment: .leading)

            if showsDueDate, let dueDate = task.dueDate {
                Text(dueDateFormatter.string(from: dueDate))
                    .font(.system(size: max(fontSize - 4, 11), weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, style == .card ? 8 : 2)
        .padding(.horizontal, style == .card ? 10 : 0)
        .background(
            Group {
                if style == .card {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color(.secondarySystemBackground))
                }
            }
        )
    }
}

private struct AccessoryCircularView: View {
    let remainingCount: Int

    var body: some View {
        ZStack {
            Circle().strokeBorder(Color.green.opacity(0.3), lineWidth: 4)
            Text("\(remainingCount)")
                .font(.system(size: 18, weight: .bold, design: .rounded))
        }
    }
}

private struct AccessoryRectangularView: View {
    let remainingCount: Int
    let topTask: WidgetTask?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Tasks")
                .font(.system(size: 13, weight: .semibold, design: .rounded))
            if let topTask {
                Text(topTask.title)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .lineLimit(1)
            } else {
                Text("No tasks")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            Text("\(remainingCount) left")
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
        }
    }
}

private struct AccessoryInlineView: View {
    let remainingCount: Int

    var body: some View {
        Text("\(remainingCount) tasks left")
    }
}
