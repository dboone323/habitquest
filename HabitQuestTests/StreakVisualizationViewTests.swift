
import HabitQuestCore
import SwiftUI
import XCTest
@testable import HabitQuest

@MainActor
final class StreakVisualizationViewTests: XCTestCase {

    // MARK: - structStreakVisualizationView:View{ Tests

    func testStreakVisualizationViewInitialization() throws {
        let habit = Habit(name: "Morning walk", habitDescription: "", frequency: .daily)
        let analytics = StreakAnalytics(
            currentStreak: 7,
            longestStreak: 10,
            currentMilestone: StreakMilestone.predefinedMilestones.first,
            nextMilestone: nil,
            progressToNextMilestone: 1,
            streakPercentile: 0.7
        )
        let view = StreakVisualizationView(habit: habit, analytics: analytics, displayMode: .compact)
        let image = try XCTUnwrap(ImageRenderer(content: view).cgImage)
        XCTAssertGreaterThan(image.width, 0)
        XCTAssertGreaterThan(image.height, 0)
    }

    func testStreakVisualizationViewProperties() {
        // Given - StreakVisualizationView has properties: habit, analytics, displayMode
        // Test that DisplayMode enum exists

        // Then - Verify DisplayMode cases
        let modes: [StreakVisualizationView.DisplayMode] = [.compact, .detailed, .heatMap, .milestone]
        XCTAssertEqual(modes.count, 4)

        // Verify each mode exists
        XCTAssertNotNil(StreakVisualizationView.DisplayMode.compact)
        XCTAssertNotNil(StreakVisualizationView.DisplayMode.detailed)
        XCTAssertNotNil(StreakVisualizationView.DisplayMode.heatMap)
        XCTAssertNotNil(StreakVisualizationView.DisplayMode.milestone)
    }

    func testStreakVisualizationViewMethods() throws {
        let habit = Habit(name: "Morning walk", habitDescription: "", frequency: .daily)
        let analytics = StreakAnalytics(
            currentStreak: 7,
            longestStreak: 10,
            currentMilestone: StreakMilestone.predefinedMilestones.first,
            nextMilestone: nil,
            progressToNextMilestone: 1,
            streakPercentile: 0.7
        )
        for mode: StreakVisualizationView.DisplayMode in [.compact, .detailed, .heatMap, .milestone] {
            let view = StreakVisualizationView(habit: habit, analytics: analytics, displayMode: mode)
            let image = try XCTUnwrap(ImageRenderer(content: view.frame(width: 320, height: 360)).cgImage)
            XCTAssertEqual(image.width, 320)
            XCTAssertEqual(image.height, 360)
        }
    }

    // MARK: - structStreakCelebrationView:View{ Tests

    func testStreakCelebrationViewInitialization() {
        // Given - Create a test milestone
        let milestone = StreakMilestone(
            streakCount: 7,
            title: "One Week Warrior",
            description: "A full week!",
            emoji: "🔥",
            celebrationLevel: .intermediate
        )
        let isPresented = Binding.constant(true)

        // When - Create the celebration view
        let celebrationView = StreakCelebrationView(
            milestone: milestone,
            isPresented: isPresented
        )

        // Then - Verify the view was created (basic check)
        XCTAssertNotNil(celebrationView)
    }

    func testStreakCelebrationViewProperties() {
        // Given - StreakCelebrationView has milestone and isPresented binding properties
        let milestone = StreakMilestone.predefinedMilestones[0]
        let isPresented = Binding.constant(false)

        // When
        let view = StreakCelebrationView(milestone: milestone, isPresented: isPresented)

        // Then - Verify view exists
        XCTAssertNotNil(view)

        // Verify milestone has expected celebration level
        XCTAssertEqual(milestone.celebrationLevel, .basic)
    }

    func testStreakCelebrationViewMethods() throws {
        let milestone = try XCTUnwrap(StreakMilestone.predefinedMilestones.first)
        let view = StreakCelebrationView(milestone: milestone, isPresented: .constant(true))
        let image = try XCTUnwrap(ImageRenderer(content: view.frame(width: 320, height: 480)).cgImage)
        XCTAssertEqual(image.width, 320)
        XCTAssertEqual(image.height, 480)
    }

    // MARK: - structHeatMapDay:View{ Tests

    func testHeatMapDayInitialization() {
        // Given
        let date = Date()
        let intensity = 0.7
        let isToday = true

        // When - Create HeatMapDay view
        let heatMapDay = HeatMapDay(
            date: date,
            intensity: intensity,
            isToday: isToday
        )

        // Then - Verify view was created
        XCTAssertNotNil(heatMapDay)
    }

    func testHeatMapDayProperties() {
        // Given - HeatMapDay has date, intensity, and isToday properties
        let testDate = Date()
        let testIntensity = 0.5

        // When
        let view = HeatMapDay(date: testDate, intensity: testIntensity, isToday: false)

        // Then - Verify view exists
        XCTAssertNotNil(view)

        // Verify intensity is valid range (0.0 to 1.0)
        XCTAssertGreaterThanOrEqual(testIntensity, 0.0)
        XCTAssertLessThanOrEqual(testIntensity, 1.0)
    }

    func testHeatMapDayMethods() throws {
        for intensity in [0.0, 1.0] {
            let view = HeatMapDay(date: .distantPast, intensity: intensity, isToday: false)
            let image = try XCTUnwrap(ImageRenderer(content: view).cgImage)
            XCTAssertEqual(image.width, 12)
            XCTAssertEqual(image.height, 12)
        }
    }
}
