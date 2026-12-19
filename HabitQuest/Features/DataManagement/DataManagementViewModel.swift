import Combine
import HabitQuestCore
import os
import OSLog
import SwiftData
import SwiftUI

/// ViewModel for DataManagementView handling export/import operations
@MainActor
public class DataManagementViewModel: ObservableObject {
    @Published var isExporting = false
    @Published var isImporting = false
    @Published var showingFileExporter = false
    @Published var showingFileImporter = false
    @Published var showingExportSuccess = false
    @Published var showingImportSuccess = false
    @Published var showingClearDataAlert = false
    @Published var showingError = false
    @Published var errorMessage = ""

    @Published var totalHabits = 0
    @Published var totalCompletions = 0
    @Published var unlockedAchievements = 0
    @Published var currentLevel = 1
    @Published var lastBackupDate = "Never"
    @Published var forgivenessThreshold: Int = StreakForgivenessConfig.threshold {
        didSet {
            StreakForgivenessConfig.threshold = forgivenessThreshold
        }
    }

    @Published var streakFreezes: Int = 0

    var exportDocument: HabitQuestBackupDocument?
    var exportFilename: String {
        DataExportService.generateExportFilename()
    }

    private static let confirmedBackupKey = "lastConfirmedBackupDate"
    private let backupDefaults: UserDefaults

    init(backupDefaults: UserDefaults = .standard) {
        self.backupDefaults = backupDefaults
        refreshBackupDate()
    }

    private var modelContext: ModelContext?
    private let logger = HabitQuestLogger(category: .dataModel)

    /// Sets the model context and loads data statistics.
    func setModelContext(_ context: ModelContext) {
        modelContext = context
        loadDataStatistics()
    }

    /// Prepares and triggers export of user data to a JSON file.
    @discardableResult
    func exportData() -> Task<Void, Never>? {
        guard let modelContext, !isExporting, !showingFileExporter else { return nil }

        isExporting = true

        return Task { [weak self] in
            guard let self else { return }
            do {
                let jsonData = try await DataExportService.exportUserData(from: modelContext)

                await MainActor.run {
                    self.exportDocument = HabitQuestBackupDocument(data: jsonData)
                    self.showingFileExporter = true
                    self.isExporting = false
                }

                logger.info("Data export prepared successfully")
            } catch {
                await MainActor.run {
                    self.isExporting = false
                    self.handleError(error)
                }
            }
        }
    }

    /// Displays the file importer for user data restoration.
    func importData() {
        showingFileImporter = true
    }

    /// Handles the result of a file export operation.
    func handleExportResult(_ result: Result<URL, Error>) {
        exportDocument = nil
        switch result {
        case let .success(url):
            logger.info("Data exported successfully to: \(url.path)")
            showingExportSuccess = true
            backupDefaults.set(Date(), forKey: Self.confirmedBackupKey)
            refreshBackupDate()

        case let .failure(error):
            logger.error("Export failed: \(error.localizedDescription)")
            handleError(error)
        }
    }

    func cancelExport() {
        exportDocument = nil
    }

    /// Handles the result of a file import operation.
    func handleImportResult(_ result: Result<[URL], Error>) {
        switch result {
        case let .success(urls):
            guard let url = urls.first else { return }

            isImporting = true

            Task { [weak self] in
                guard let self else { return }
                do {
                    let data = try Data(contentsOf: url)

                    guard let modelContext else {
                        throw DataExportError.importFailed("Model context not available")
                    }

                    try await DataExportService.importUserData(
                        from: data,
                        into: modelContext,
                        replaceExisting: true
                    )

                    await MainActor.run {
                        self.isImporting = false
                        self.showingImportSuccess = true
                        self.loadDataStatistics() // Refresh stats after import
                    }

                    logger.info("Data imported successfully from: \(url.path)")
                } catch {
                    await MainActor.run {
                        self.isImporting = false
                        self.handleError(error)
                    }
                }
            }

        case let .failure(error):
            logger.error("Import selection failed: \(error.localizedDescription)")
            handleError(error)
        }
    }

    /// Clears all user data from storage.
    @discardableResult
    func clearAllData() -> Task<Void, Never>? {
        guard let modelContext, !isExporting, !showingFileExporter else { return nil }

        return Task { [weak self] in
            guard let self else { return }
            do {
                // Delete all data using the service
                try await clearAllDataFromService(modelContext)

                await MainActor.run {
                    self.loadDataStatistics() // Refresh stats
                    self.backupDefaults.removeObject(forKey: Self.confirmedBackupKey)
                    self.refreshBackupDate()
                }

                logger.info("All data cleared successfully")
            } catch {
                await MainActor.run {
                    self.handleError(error)
                }
            }
        }
    }

    /// Load current data statistics
    private func loadDataStatistics() {
        guard let modelContext else { return }

        do {
            // Load habits
            let habitsDescriptor = FetchDescriptor<Habit>()
            let habits = try modelContext.fetch(habitsDescriptor)
            totalHabits = habits.count

            // Load completions
            let logsDescriptor = FetchDescriptor<HabitLog>()
            let logs = try modelContext.fetch(logsDescriptor)
            totalCompletions = logs.count

            // Load achievements
            let achievementsDescriptor = FetchDescriptor<Achievement>()
            let achievements = try modelContext.fetch(achievementsDescriptor)
            unlockedAchievements = achievements.filter(\.isUnlocked).count

            // Load player profile
            let profileDescriptor = FetchDescriptor<PlayerProfile>()
            let profiles = try modelContext.fetch(profileDescriptor)
            currentLevel = profiles.first?.level ?? 1
            streakFreezes = profiles.first?.streakFreezes ?? 0
            forgivenessThreshold = StreakForgivenessConfig.threshold

            logger.info(
                "Loaded data statistics: \(totalHabits) habits, \(totalCompletions) completions"
            )
        } catch {
            logger.error("Failed to load data statistics: \(error.localizedDescription)")
            handleError(error)
        }
    }

    /// Legacy dates were written before the picker saved; only display confirmed saves.
    private func refreshBackupDate() {
        guard let date = backupDefaults.object(forKey: Self.confirmedBackupKey) as? Date else {
            lastBackupDate = "Never"
            return
        }
        lastBackupDate = date.formatted(date: .abbreviated, time: .shortened)
    }

    /// Handle errors and show user-friendly messages
    private func handleError(_ error: Error) {
        if let dataError = error as? DataExportError {
            errorMessage = dataError.localizedDescription
        } else {
            errorMessage = "An unexpected error occurred: \(error.localizedDescription)"
        }
        showingError = true
    }

    /// Clear all data using a background task
    private func clearAllDataFromService(_ modelContext: ModelContext) async throws {
        // Delete all existing data
        let profileDescriptor = FetchDescriptor<PlayerProfile>()
        let profiles = try modelContext.fetch(profileDescriptor)
        profiles.forEach { modelContext.delete($0) }

        let habitsDescriptor = FetchDescriptor<Habit>()
        let habits = try modelContext.fetch(habitsDescriptor)
        habits.forEach { modelContext.delete($0) }

        let logsDescriptor = FetchDescriptor<HabitLog>()
        let logs = try modelContext.fetch(logsDescriptor)
        logs.forEach { modelContext.delete($0) }

        let achievementsDescriptor = FetchDescriptor<Achievement>()
        let achievements = try modelContext.fetch(achievementsDescriptor)
        achievements.forEach { modelContext.delete($0) }

        try modelContext.save()
    }
}
