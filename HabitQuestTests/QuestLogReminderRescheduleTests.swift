import HabitQuestCore
import SwiftData
import UserNotifications
import XCTest
@testable import HabitQuest

@MainActor
final class QuestLogReminderRescheduleTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!
    private var viewModel: QuestLogViewModel!

    override func setUp() async throws {
        try await super.setUp()
        container = try SharedModelContainer.createContainer(inMemoryOnly: true)
        context = ModelContext(container)
        viewModel = QuestLogViewModel()
        viewModel.setModelContext(context)
    }

    override func tearDown() async throws {
        if let habits = try? context.fetch(FetchDescriptor<Habit>()) {
            for habit in habits {
                HabitNotificationService.shared.cancelNotifications(for: habit.id)
            }
        }
        viewModel = nil
        context = nil
        container = nil
        try await super.tearDown()
    }

    func testUpdateHabitReschedulesAndDisablesPendingNotifications() async throws {
        let calendar = Calendar.current
        let initialTime = try XCTUnwrap(calendar.date(from: DateComponents(
            year: 2026,
            month: 11,
            day: 26,
            hour: 8,
            minute: 0
        )))
        let habit = Habit(
            name: "Stretch",
            habitDescription: "Morning mobility",
            frequency: .custom,
            scheduledDays: [2, 4],
            reminderTime: initialTime
        )
        context.insert(habit)
        try context.save()
        defer { HabitNotificationService.shared.cancelNotifications(for: habit.id) }

        let service = HabitNotificationService.shared
        let center = UNUserNotificationCenter.current()
        let prefix = "scheduled_\(habit.id.uuidString)_"
        let initialOutcome = await service.scheduleCalendarReminders(for: habit)
        try await assertReconciliation(
            initialOutcome,
            requests: service.calendarReminderRequests(for: habit),
            expected: ["\(prefix)2", "\(prefix)4"],
            prefix: prefix,
            hour: 8,
            minute: 0,
            center: center
        )

        // Edit reminder time and scheduled days via QuestLogViewModel.updateHabit
        let updatedTime = try XCTUnwrap(calendar.date(from: DateComponents(
            year: 2026,
            month: 11,
            day: 26,
            hour: 19,
            minute: 30
        )))
        habit.scheduledDays = [3, 5, 7]
        habit.reminderTime = updatedTime

        viewModel.updateHabit(habit)
        let updateTask = try XCTUnwrap(viewModel.lastReminderTask)
        try await assertReconciliation(
            updateTask.value,
            requests: service.calendarReminderRequests(for: habit),
            expected: ["\(prefix)3", "\(prefix)5", "\(prefix)7"],
            prefix: prefix,
            hour: 19,
            minute: 30,
            center: center
        )

        // Disable reminder and verify all pending requests for this habit are removed
        habit.reminderTime = nil
        viewModel.updateHabit(habit)
        let disableTask = try XCTUnwrap(viewModel.lastReminderTask)
        let disabled = await disableTask.value
        XCTAssertEqual(disabled, .cleared)
        XCTAssertTrue(service.calendarReminderRequests(for: habit).isEmpty)

        let remainingPending = await center.pendingNotificationRequests()
            .filter { $0.identifier.contains(habit.id.uuidString) }
        XCTAssertTrue(remainingPending.isEmpty)
    }

    private func assertReconciliation(
        _ outcome: HabitNotificationService.CalendarReminderOutcome,
        requests: [UNNotificationRequest],
        expected: Set<String>,
        prefix: String,
        hour: Int,
        minute: Int,
        center: UNUserNotificationCenter
    ) async throws {
        XCTAssertEqual(Set(requests.map(\.identifier)), expected)
        for request in requests {
            let trigger = try XCTUnwrap(request.trigger as? UNCalendarNotificationTrigger)
            XCTAssertTrue(trigger.repeats)
            XCTAssertEqual(trigger.dateComponents.hour, hour)
            XCTAssertEqual(trigger.dateComponents.minute, minute)
        }
        let pending = await center.pendingNotificationRequests().filter { $0.identifier.hasPrefix(prefix) }
        switch outcome {
        case let .submitted(identifiers):
            XCTAssertEqual(Set(identifiers), expected)
            XCTAssertEqual(Set(pending.map(\.identifier)), expected)
            for request in pending {
                let trigger = try XCTUnwrap(request.trigger as? UNCalendarNotificationTrigger)
                XCTAssertEqual(trigger.dateComponents.hour, hour)
                XCTAssertEqual(trigger.dateComponents.minute, minute)
            }
        case let .authorizationRequired(identifiers):
            // Real first-run hosts cannot deliver reminders without user opt-in.
            let authorization = await center.notificationSettings().authorizationStatus
            XCTAssertTrue([.notDetermined, .denied].contains(authorization))
            XCTAssertEqual(Set(identifiers), expected)
            XCTAssertTrue(pending.isEmpty)
        case .cleared, .submissionFailed:
            XCTFail("The planned reminder reconciliation failed: \(outcome)")
        }
    }
}
