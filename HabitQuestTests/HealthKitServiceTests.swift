import SwiftData
import XCTest
@testable import HabitQuestCore

final class HealthKitServiceTests: XCTestCase {
    private var container: ModelContainer!
    private var modelContext: ModelContext!

    @MainActor
    override func setUp() async throws {
        try await super.setUp()
        container = try ModelContainer(
            for: Habit.self, HabitLog.self, PlayerProfile.self, HabitQuestCore.Achievement.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        modelContext = ModelContext(container)
    }

    @MainActor
    override func tearDown() async throws {
        container = nil
        modelContext = nil
        try await super.tearDown()
    }

    @MainActor
    func testDisconnectInvalidatesPendingStepsEvenAfterReconnect() async throws {
        let suite = "HealthKitServiceTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let service = HealthKitService(defaults: defaults)
        service.isAuthorized = true

        let started = AsyncStream<Void>.makeStream()
        let release = AsyncStream<Void>.makeStream()
        var followOnReads = 0
        let previous = Task { @MainActor in
            await service.refreshMetrics(
                readSteps: {
                    started.continuation.finish()
                    for await _ in release.stream {}
                    return 8000
                },
                readEnergy: { followOnReads += 1
                    return 500
                },
                readSleep: { followOnReads += 1
                    return 8
                }
            )
        }
        for await _ in started.stream {}

        service.disconnect()
        XCTAssertEqual(service.currentSnapshot, HealthMetricsSnapshot())
        service.isAuthorized = true
        await service.refreshMetrics(readSteps: { 15 }, readEnergy: { 20 }, readSleep: { 1 })
        release.continuation.finish()
        await previous.value

        XCTAssertEqual(followOnReads, 0)
        XCTAssertEqual(service.currentSnapshot, HealthMetricsSnapshot(steps: 15, activeEnergy: 20, sleepHours: 1))
        XCTAssertNil(service.statusMessage)
    }

    @MainActor
    func testDisconnectClearsPartialMetricsAndSuppressesPendingReadError() async throws {
        let suite = "HealthKitServiceTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let service = HealthKitService(defaults: defaults)
        service.isAuthorized = true

        let started = AsyncStream<Void>.makeStream()
        let release = AsyncStream<Void>.makeStream()
        var sleepReads = 0
        let pending = Task { @MainActor in
            await service.refreshMetrics(
                readSteps: { 600 },
                readEnergy: {
                    started.continuation.finish()
                    for await _ in release.stream {}
                    throw HealthKitError.notAuthorized
                },
                readSleep: { sleepReads += 1
                    return 8
                }
            )
        }
        for await _ in started.stream {}

        XCTAssertEqual(service.stepCount, 600)
        service.disconnect()
        release.continuation.finish()
        await pending.value

        XCTAssertFalse(service.isAuthorized)
        XCTAssertEqual(sleepReads, 0)
        XCTAssertEqual(service.currentSnapshot, HealthMetricsSnapshot())
        XCTAssertNil(service.statusMessage)
    }

    @MainActor
    func testAutoFillCompletesHabitWhenTargetMetAndAwardsXP() throws {
        let profile = PlayerProfile()
        modelContext.insert(profile)

        let stepsHabit = Habit(
            name: "Walk 8,000 Steps",
            habitDescription: "Daily movement",
            frequency: .daily,
            xpValue: 20,
            healthMetric: .steps,
            targetValue: 8000
        )
        let energyHabit = Habit(
            name: "Burn 500 kcal",
            habitDescription: "Active energy",
            frequency: .daily,
            xpValue: 15,
            healthMetric: .activeEnergy,
            targetValue: 500
        )
        let sleepHabit = Habit(
            name: "Sleep 7.5 Hours",
            habitDescription: "Rest well",
            frequency: .daily,
            xpValue: 25,
            healthMetric: .sleepHours,
            targetValue: 7.5
        )

        modelContext.insert(stepsHabit)
        modelContext.insert(energyHabit)
        modelContext.insert(sleepHabit)
        try modelContext.save()

        let snapshot = HealthMetricsSnapshot(steps: 9200, activeEnergy: 320, sleepHours: 8.0)
        let completedCount = HealthKitService.shared.autoFillHabits(
            [stepsHabit, energyHabit, sleepHabit],
            in: modelContext,
            snapshot: snapshot
        )

        XCTAssertEqual(completedCount, 2)
        XCTAssertTrue(stepsHabit.isCompletedToday)
        XCTAssertFalse(energyHabit.isCompletedToday)
        XCTAssertTrue(sleepHabit.isCompletedToday)
        XCTAssertEqual(profile.currentXP, 45)
        XCTAssertTrue(stepsHabit.logs.first?.notes?.contains("Auto-logged from Apple Health") ?? false)
    }

    @MainActor
    func testAutoFillIsIdempotentForSameDay() throws {
        let profile = PlayerProfile()
        modelContext.insert(profile)

        let stepsHabit = Habit(
            name: "Walk 5,000 Steps",
            habitDescription: "Daily steps",
            frequency: .daily,
            xpValue: 10,
            healthMetric: .steps,
            targetValue: 5000
        )
        modelContext.insert(stepsHabit)
        try modelContext.save()

        let snapshot = HealthMetricsSnapshot(steps: 6500)
        let firstCount = HealthKitService.shared.autoFillHabits([stepsHabit], in: modelContext, snapshot: snapshot)
        let secondCount = HealthKitService.shared.autoFillHabits([stepsHabit], in: modelContext, snapshot: snapshot)

        XCTAssertEqual(firstCount, 1)
        XCTAssertEqual(secondCount, 0)
        XCTAssertEqual(stepsHabit.logs.count, 1)
        XCTAssertEqual(profile.currentXP, 10)
    }

    @MainActor
    func testAutoFillDegradesGracefullyWithoutSnapshotWhenUnauthorized() throws {
        let stepsHabit = Habit(
            name: "Walk 10,000 Steps",
            habitDescription: "Daily steps",
            frequency: .daily,
            xpValue: 10,
            healthMetric: .steps,
            targetValue: 10000
        )
        modelContext.insert(stepsHabit)
        try modelContext.save()

        let wasAuthorized = HealthKitService.shared.isAuthorized
        HealthKitService.shared.isAuthorized = false
        defer { HealthKitService.shared.isAuthorized = wasAuthorized }

        let count = HealthKitService.shared.autoFillHabits([stepsHabit], in: modelContext)
        XCTAssertEqual(count, 0)
        XCTAssertFalse(stepsHabit.isCompletedToday)
        XCTAssertTrue(stepsHabit.logs.isEmpty)
    }

    @MainActor
    func testAutoFillSkipsHabitsNotDueTodayEvenWhenThresholdMet() throws {
        let profile = PlayerProfile()
        modelContext.insert(profile)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        // 2026-11-23 is Monday (weekday = 2)
        let monday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 11, day: 23)))
        let tuesday = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: monday))

        // Scheduled only on Wednesday (weekday = 4) and Friday (weekday = 6)
        let weekdayHabit = Habit(
            name: "MWF Run",
            habitDescription: "Wed/Fri only",
            frequency: .custom,
            xpValue: 30,
            healthMetric: .steps,
            targetValue: 5000,
            scheduledDays: [4, 6]
        )

        // Scheduled every 3 days starting on Monday -> not due on Tuesday
        let intervalHabit = Habit(
            name: "Interval Steps",
            habitDescription: "Every 3 days",
            frequency: .custom,
            xpValue: 25,
            healthMetric: .steps,
            targetValue: 5000,
            customIntervalDays: 3
        )
        intervalHabit.creationDate = monday

        modelContext.insert(weekdayHabit)
        modelContext.insert(intervalHabit)
        try modelContext.save()

        let snapshot = HealthMetricsSnapshot(steps: 12000)
        let completedCount = HealthKitService.shared.autoFillHabits(
            [weekdayHabit, intervalHabit],
            in: modelContext,
            snapshot: snapshot,
            on: tuesday,
            calendar: calendar
        )

        XCTAssertEqual(completedCount, 0)
        XCTAssertTrue(weekdayHabit.logs.isEmpty)
        XCTAssertTrue(intervalHabit.logs.isEmpty)
        XCTAssertEqual(profile.currentXP, 0)
    }
}
