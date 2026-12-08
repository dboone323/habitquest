//
// HabitNotificationService.swift
// HabitQuestCore
//

import Foundation
import OSLog
import UserNotifications

private let logger = Logger(subsystem: "com.habitquest.core", category: "HabitNotificationService")

/// Unified service for managing habit-related notifications and contextual reminders.
/// Consolidated from legacy SmartNotificationService, NotificationManager, and BehavioralAdaptationService.
@MainActor
public final class HabitNotificationService: NSObject, UNUserNotificationCenterDelegate {
    public static let shared = HabitNotificationService()

    private let notificationCenter = UNUserNotificationCenter.current()

    override private init() {
        super.init()
        notificationCenter.delegate = self
    }

    // MARK: - Authorization

    /// Requests user permission to send notifications.
    public func requestAuthorization() async throws -> Bool {
        let granted = try await notificationCenter.requestAuthorization(options: [.alert, .sound, .badge])
        if granted {
            logger.info("Notification permission granted.")
        } else {
            logger.warning("Notification permission denied.")
        }
        return granted
    }

    // MARK: - Basic Scheduling

    /// Schedules a simple one-off notification.
    public func scheduleNotification(
        title: String,
        body: String,
        after timeInterval: TimeInterval,
        identifier: String = UUID().uuidString
    ) async throws {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.interruptionLevel = .active

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: timeInterval, repeats: false)
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)

        try await notificationCenter.add(request)
        logger.info("Scheduled notification: \(identifier)")
    }

    /// Cancels all pending notifications for a specific habit.
    public func cancelNotifications(for habitId: UUID) {
        var identifiers = [
            habitId.uuidString,
            "urgent_\(habitId.uuidString)",
            "milestone_\(habitId.uuidString)",
            "nudge_\(habitId.uuidString)",
        ]
        for weekday in 1...7 {
            identifiers.append("scheduled_\(habitId.uuidString)_\(weekday)")
        }
        identifiers.append("scheduled_\(habitId.uuidString)_daily")
        identifiers.append("scheduled_\(habitId.uuidString)_monthly")
        notificationCenter.removePendingNotificationRequests(withIdentifiers: identifiers)
        logger.info("Cancelled notifications for habit: \(habitId.uuidString)")
    }

    public enum CalendarReminderOutcome: Equatable, Sendable {
        case cleared
        case authorizationRequired([String])
        case submitted([String])
        case submissionFailed([String])
    }

    /// Cancels existing notifications and reconciles the habit's current reminder configuration.
    @discardableResult
    public func rescheduleReminders(for habit: Habit) async -> CalendarReminderOutcome {
        await scheduleCalendarReminders(for: habit)
    }

    /// Computes calendar trigger date components for a habit's configured reminder time, frequency, and schedule.
    public func notificationTriggerDateComponents(for habit: Habit, calendar: Calendar = .current) -> [DateComponents] {
        guard let reminderTime = habit.reminderTime else { return [] }
        let timeComponents = calendar.dateComponents([.hour, .minute], from: reminderTime)
        guard let hour = timeComponents.hour, let minute = timeComponents.minute else { return [] }

        if let scheduledDays = habit.scheduledDays, !scheduledDays.isEmpty {
            let uniqueWeekdays = Set(scheduledDays.filter { (1...7).contains($0) }).sorted()
            if !uniqueWeekdays.isEmpty {
                return uniqueWeekdays.map { weekday in
                    var components = DateComponents()
                    components.hour = hour
                    components.minute = minute
                    components.weekday = weekday
                    return components
                }
            }
        }

        switch habit.frequency {
        case .daily:
            var dailyComponents = DateComponents()
            dailyComponents.hour = hour
            dailyComponents.minute = minute
            return [dailyComponents]

        case .weekly:
            var weeklyComponents = DateComponents()
            weeklyComponents.hour = hour
            weeklyComponents.minute = minute
            weeklyComponents.weekday = 2 // Monday default weekly check-in
            return [weeklyComponents]

        case .monthly:
            var monthlyComponents = DateComponents()
            monthlyComponents.hour = hour
            monthlyComponents.minute = minute
            monthlyComponents.day = 1 // First of month
            return [monthlyComponents]

        case .custom:
            if let interval = habit.customIntervalDays, interval > 1 {
                let startDay = calendar.startOfDay(for: habit.creationDate)
                let weekdays = stride(from: 0, to: 7, by: interval).compactMap { offset -> Int? in
                    guard let date = calendar.date(byAdding: .day, value: offset, to: startDay) else { return nil }
                    return calendar.component(.weekday, from: date)
                }
                let uniqueWeekdays = Set(weekdays).sorted()
                return uniqueWeekdays.map { weekday in
                    var components = DateComponents()
                    components.hour = hour
                    components.minute = minute
                    components.weekday = weekday
                    return components
                }
            }

            var dailyComponents = DateComponents()
            dailyComponents.hour = hour
            dailyComponents.minute = minute
            return [dailyComponents]
        }
    }

    /// The exact repeating calendar requests the system adapter submits for this habit.
    public func calendarReminderRequests(for habit: Habit) -> [UNNotificationRequest] {
        notificationTriggerDateComponents(for: habit).map { components in
            let content = UNMutableNotificationContent()
            content.title = "Quest Reminder"
            content.body = "Time for your habit: \(habit.name)"
            content.sound = .default

            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
            let suffix = if let weekday = components.weekday {
                "\(weekday)"
            } else if components.day != nil {
                "monthly"
            } else {
                "daily"
            }
            return UNNotificationRequest(
                identifier: "scheduled_\(habit.id.uuidString)_\(suffix)",
                content: content,
                trigger: trigger
            )
        }
    }

    /// Schedules calendar reminders without silently treating a permission failure as success.
    @discardableResult
    public func scheduleCalendarReminders(for habit: Habit) async -> CalendarReminderOutcome {
        cancelNotifications(for: habit.id)
        let requests = calendarReminderRequests(for: habit)
        guard !requests.isEmpty else { return .cleared }

        let status = await notificationCenter.notificationSettings().authorizationStatus
        let authorized: Bool
        #if os(iOS)
            authorized = [.authorized, .provisional, .ephemeral].contains(status)
        #else
            authorized = [.authorized, .provisional].contains(status)
        #endif
        let identifiers = requests.map(\.identifier)
        guard authorized else { return .authorizationRequired(identifiers) }

        var failed: [String] = []
        for request in requests {
            do {
                try await notificationCenter.add(request)
            } catch {
                failed.append(request.identifier)
                logger.error("Calendar reminder submission failed: \(error.localizedDescription)")
            }
        }
        return failed.isEmpty ? .submitted(identifiers) : .submissionFailed(failed)
    }

    // MARK: - Smart Contextual Reminders

    /// Analyzes habit context and schedules appropriate "Smart" reminders.
    public func scheduleSmartReminders(for habit: Habit) async {
        if habit.reminderTime != nil {
            await scheduleCalendarReminders(for: habit)
            return
        }

        let context = analyzeHabitContext(habit: habit)

        switch context {
        case .streakAtRisk:
            try? await scheduleUrgentReminder(for: habit)
        case .milestoneApproaching:
            try? await scheduleMilestonePrompt(for: habit)
        case .lowEngagement:
            try? await scheduleMotivationalNudge(for: habit)
        case .optimalTime, .normal:
            try? await scheduleStandardReminder(for: habit)
        }
    }

    private func analyzeHabitContext(habit: Habit) -> HabitContext {
        let recentLogs = habit.logs.suffix(7)
        let completionRate = recentLogs.isEmpty
            ? 1.0
            : Double(recentLogs.filter(\.isCompleted).count) / Double(recentLogs.count)

        if habit.streak > 0 && completionRate < 0.3 {
            return .streakAtRisk
        }

        if habit.streak > 0 && (habit.streak % 10 == 9 || habit.streak == 6) {
            return .milestoneApproaching
        }

        if completionRate < 0.5 && habit.logs.count > 10 {
            return .lowEngagement
        }

        return .normal
    }

    private func scheduleUrgentReminder(for habit: Habit) async throws {
        let content = UNMutableNotificationContent()
        content.title = "🔥 Keep the \(habit.streak)-day streak alive!"
        content.body = "Your streak for '\(habit.name)' is at risk! Complete it now to keep the fire burning!"
        content.sound = .default
        content.interruptionLevel = .timeSensitive

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1800, repeats: false) // 30 mins
        let request = UNNotificationRequest(
            identifier: "urgent_\(habit.id.uuidString)",
            content: content,
            trigger: trigger
        )
        try await notificationCenter.add(request)
    }

    private func scheduleMilestonePrompt(for habit: Habit) async throws {
        let content = UNMutableNotificationContent()
        content.title = "⭐️ Milestone Ahead!"
        content.body = "You're just one day away from a major milestone for '\(habit.name)'. You've got this!"
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 3600, repeats: false)
        let request = UNNotificationRequest(
            identifier: "milestone_\(habit.id.uuidString)",
            content: content,
            trigger: trigger
        )
        try await notificationCenter.add(request)
    }

    private func scheduleMotivationalNudge(for habit: Habit) async throws {
        let content = UNMutableNotificationContent()
        content.title = "💪 Re-engage!"
        content.body = "Remember why you started '\(habit.name)'. Taking one small step today "
            + "can restore your momentum."
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 7200, repeats: false)
        let request = UNNotificationRequest(
            identifier: "nudge_\(habit.id.uuidString)",
            content: content,
            trigger: trigger
        )
        try await notificationCenter.add(request)
    }

    private func scheduleStandardReminder(for habit: Habit) async throws {
        let content = UNMutableNotificationContent()
        content.title = "Quest Reminder"
        content.body = "Time to work on your habit: \(habit.name)."
        content.sound = .default

        // Example: Schedule for tomorrow same time if not completed
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 86400, repeats: false)
        let request = UNNotificationRequest(identifier: habit.id.uuidString, content: content, trigger: trigger)
        try await notificationCenter.add(request)
    }

    // MARK: - UNUserNotificationCenterDelegate

    public nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }
}
