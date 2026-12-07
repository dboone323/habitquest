import HabitQuestCore
import SwiftData
import SwiftUI

/// View displaying all user habits with management capabilities
/// Users can view, add, edit, and delete their quests from this central location
public struct QuestLogView: View {
    @StateObject private var viewModel = QuestLogViewModel()
    @Environment(\.modelContext) private var modelContext

    public var body: some View {
        HabitNavigationContainer {
            VStack {
                if viewModel.allHabits.isEmpty {
                    EmptyQuestLogView()
                } else {
                    QuestListView(
                        habits: viewModel.allHabits,
                        onDelete: viewModel.deleteHabit,
                        onEdit: viewModel.editHabit
                    )
                }
            }
            .navigationTitle("Quest Log")
            .toolbar(content: {
                ToolbarItem(placement: .primaryAction) {
                    Button("Add Quest", systemImage: "plus") {
                        viewModel.showingAddQuest = true
                    }
                    .accessibilityLabel("Add Quest")
                }
            })
            .sheet(isPresented: $viewModel.showingAddQuest) {
                AddEditQuestView(
                    habit: nil,
                    onSave: viewModel.addHabit
                )
            }
            .sheet(item: $viewModel.editingHabit) { habit in
                AddEditQuestView(
                    habit: habit,
                    onSave: viewModel.updateHabit
                )
            }
            .onAppear {
                viewModel.setModelContext(modelContext)
            }
        }
    }
}

/// Empty state when no quests exist
private struct EmptyQuestLogView: View {
    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "book.closed")
                .font(.system(size: 60))
                .foregroundColor(.secondary)

            Text("No Quests in Your Log")
                .font(.title2)
                .fontWeight(.semibold)

            Text("Start your journey by adding your first habit quest")
                .font(.body)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
    }
}

/// List of all quests with management options
private struct QuestListView: View {
    let habits: [Habit]
    let onDelete: (Habit) -> Void
    let onEdit: (Habit) -> Void

    var body: some View {
        List {
            ForEach(habits, id: \.id) { habit in
                QuestLogRowView(
                    habit: habit,
                    onEdit: onEdit
                )
            }
            .onDelete { indexSet in
                for index in indexSet {
                    onDelete(habits[index])
                }
            }
        }
    }
}

/// Individual quest row in the log
private struct QuestLogRowView: View {
    let habit: Habit
    let onEdit: (Habit) -> Void

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 6) {
                Text(habit.name)
                    .font(.headline)

                Text(habit.habitDescription)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(2)

                HStack(spacing: 12) {
                    QuestStatChip(
                        icon: "star.fill",
                        text: "\(habit.xpValue) XP",
                        color: .blue
                    )

                    QuestStatChip(
                        icon: "flame.fill",
                        text: "\(habit.streak)",
                        color: .orange
                    )

                    QuestStatChip(
                        icon: "calendar",
                        text: habit.frequency.displayName,
                        color: .green
                    )

                    QuestStatChip(
                        icon: "checkmark.circle",
                        text: "\(habit.logs.count)",
                        color: .purple
                    )
                }
            }

            Spacer()

            Button {
                onEdit(habit)
            } label: {
                Image(systemName: "pencil")
                    .foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

/// Small stat chip component
private struct QuestStatChip: View {
    let icon: String
    let text: String
    let color: Color

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.caption)
            Text(text)
                .font(.caption)
        }
        .foregroundColor(color)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(color.opacity(0.15))
        .cornerRadius(4)
    }
}

/// Add/Edit quest form view
private struct AddEditQuestView: View {
    let habit: Habit?
    let onSave: (Habit) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var draft: QuestFormDraft

    init(habit: Habit?, onSave: @escaping (Habit) -> Void) {
        self.habit = habit
        self.onSave = onSave
        _draft = State(initialValue: QuestFormDraft(habit: habit))
    }

    var isEditing: Bool {
        habit != nil
    }

    var body: some View {
        HabitNavigationContainer(isSheet: true) {
            Form {
                QuestFormSections(
                    draft: $draft,
                    settingsTitle: "Quest Settings",
                    xpLabelPrefix: "XP Reward",
                    maxXP: 100
                )

                if isEditing, let habit {
                    Section("Quest Stats") {
                        HStack {
                            Text("Current Streak")
                            Spacer()
                            Text("\(habit.streak)")
                                .foregroundColor(.secondary)
                        }

                        HStack {
                            Text("Total Completions")
                            Spacer()
                            Text("\(habit.logs.count)")
                                .foregroundColor(.secondary)
                        }

                        HStack {
                            Text("Created")
                            Spacer()
                            Text(habit.creationDate, style: .date)
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }
            .navigationTitle(isEditing ? "Edit Quest" : "New Quest")
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") {
                            dismiss()
                        }
                        .accessibilityLabel("Cancel")
                    }

                    ToolbarItem(placement: .confirmationAction) {
                        Button(isEditing ? "Save" : "Add") {
                            saveQuest()
                        }
                        .accessibilityLabel(isEditing ? "Save" : "Add")
                        .disabled(draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
        }
    }

    private func saveQuest() {
        if let existingHabit = habit {
            draft.apply(to: existingHabit)
            onSave(existingHabit)
        } else {
            onSave(draft.makeHabit())
        }

        dismiss()
    }
}

#Preview {
    QuestLogView()
}
