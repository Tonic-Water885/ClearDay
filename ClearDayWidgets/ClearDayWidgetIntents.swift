import AppIntents
import Foundation

struct ToggleTaskIntent: AppIntent {
    static var title: LocalizedStringResource = "Toggle Task"

    @Parameter(title: "Task ID")
    var taskID: String

    @Parameter(title: "Task Date")
    var date: Date

    init() {}

    init(taskID: String, date: Date) {
        self.taskID = taskID
        self.date = date
    }

    func perform() async throws -> some IntentResult {
        guard var snapshot = WidgetSharedStore.readTaskSnapshot() else { return .result() }
        guard Calendar.current.isDate(snapshot.date, inSameDayAs: date) else { return .result() }
        if let index = snapshot.tasks.firstIndex(where: { $0.id.uuidString == taskID }) {
            snapshot.tasks[index].isCompleted.toggle()
            WidgetSharedStore.writeTaskSnapshot(snapshot)
        }
        return .result()
    }
}
