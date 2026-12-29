import SwiftUI
import UIKit

struct WeekView: View {
    @EnvironmentObject private var sessionStore: SessionStore
    @StateObject private var viewModel = WeekViewModel()
    @State private var showAddTask = false
    @State private var showAddMeal = false
    @State private var showMealsOverview = false
    @State private var editingTask: WeekTask?
    @State private var editingMeal: WeekMeal?
    @State private var noteText = ""
    @State private var draggingId: String?
    @State private var dragOffset: CGFloat = 0
    @State private var dragFromIndex = 0
    @State private var dragIds: [String] = []
    @State private var rowHeights: [String: CGFloat] = [:]
    private let rowSpacing: CGFloat = 10

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header
                if viewModel.isOffline {
                    offlineBanner
                }
                dayStrip
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        mealsSection
                        tasksSection
                        notesSection
                        if let error = viewModel.errorMessage, !viewModel.isOffline {
                            Text(error)
                                .font(AppTheme.captionFont)
                                .foregroundStyle(.red)
                        }
                    }
                    .padding(16)
                }
                .scrollDisabled(draggingId != nil)
            }
            .background(AppTheme.background)
            .navigationBarHidden(true)
            .sheet(isPresented: $showAddTask) {
                TaskEditorSheet(viewModel: viewModel, task: nil)
                    .environmentObject(sessionStore)
            }
            .sheet(item: $editingTask) { task in
                TaskEditorSheet(viewModel: viewModel, task: task)
                    .environmentObject(sessionStore)
            }
            .sheet(isPresented: $showAddMeal) {
                MealEditorSheet(viewModel: viewModel, meal: nil)
                    .environmentObject(sessionStore)
            }
            .sheet(item: $editingMeal) { meal in
                MealEditorSheet(viewModel: viewModel, meal: meal)
                    .environmentObject(sessionStore)
            }
            .sheet(isPresented: $showMealsOverview) {
                WeekMealsOverview(viewModel: viewModel)
                    .environmentObject(sessionStore)
            }
            .task {
                await viewModel.startVisibleSession()
            }
            .onDisappear {
                viewModel.stopVisibleSession()
            }
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(roleLabel)
                    .font(AppTheme.captionFont)
                    .foregroundStyle(Color.white.opacity(0.8))
                Text(L10n.t("week.title", language: sessionStore.language))
                    .font(AppTheme.titleFont)
                    .foregroundStyle(.white)
            }
            Spacer()
        }
        .padding(20)
        .background(AppTheme.header)
    }

    private var roleLabel: String {
        viewModel.role == .helper
            ? L10n.t("role.helper", language: sessionStore.language)
            : L10n.t("role.family", language: sessionStore.language)
    }

    private var offlineBanner: some View {
        Text(L10n.t("error.offline_cached", language: sessionStore.language))
            .font(AppTheme.captionFont)
            .foregroundStyle(AppTheme.warning)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(AppTheme.warningBackground)
    }

    private var dayStrip: some View {
        HStack(spacing: 6) {
            ForEach(Array(viewModel.weekDates.enumerated()), id: \.offset) { index, date in
                Button {
                    viewModel.selectDate(date)
                } label: {
                    VStack(spacing: 4) {
                        Text(weekdayLabel(index))
                            .font(.system(size: 14, weight: .bold))
                        Text(dayNumber(date))
                            .font(.system(size: 18, weight: .bold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .foregroundStyle(viewModel.selectedDate == date ? Color.white : AppTheme.text)
                    .background(viewModel.selectedDate == date ? AppTheme.header : AppTheme.dayIdle)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }
        }
        .padding(12)
    }

    private var mealsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text(L10n.t("week.meals", language: sessionStore.language))
                    .font(AppTheme.headingFont)
                    .foregroundStyle(AppTheme.accent)
                Spacer()
                Button(L10n.t("week.overview", language: sessionStore.language)) {
                    showMealsOverview = true
                }
                .font(AppTheme.captionFont)
                if viewModel.canEditPlan {
                    PlusCircleButton(
                        accessibilityLabel: L10n.t("week.add_meal", language: sessionStore.language),
                        enabled: viewModel.canWrite && !viewModel.isSaving
                    ) {
                        showAddMeal = true
                    }
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                if viewModel.selectedMeals.isEmpty {
                    EmptyDayCard(
                        message: L10n.t("week.no_meals", language: sessionStore.language),
                        actionTitle: viewModel.canEditPlan ? L10n.t("week.add_first_meal", language: sessionStore.language) : nil,
                        enabled: viewModel.canWrite && !viewModel.isSaving
                    ) {
                        showAddMeal = true
                    }
                }
                ForEach(Array(viewModel.selectedMeals.enumerated()), id: \.element.id) { index, meal in
                    mealCard(meal)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .modifier(RowReorderModifier(
                            itemId: meal.id,
                            draggingId: draggingId,
                            offset: rowOffset(itemId: meal.id, index: index, ids: viewModel.selectedMeals.map(\.id)),
                            onHeight: { rowHeights[meal.id] = $0 }
                        ))
                        .highPriorityGesture(cardDragGesture(
                            itemId: meal.id,
                            ids: viewModel.selectedMeals.map(\.id),
                            isMeal: true
                        ))
                }
            }
            .id(viewModel.selectedDate)
            .transition(.opacity.combined(with: .move(edge: .top)))
        }
        .animation(.easeInOut(duration: 0.25), value: viewModel.selectedDate)
        .animation(.spring(response: 0.35, dampingFraction: 0.82), value: viewModel.selectedMeals.map(\.id))
    }

    private func mealCard(_ meal: WeekMeal) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if viewModel.canEditPlan {
                    dragHandle
                }
                Text(slotLabel(meal.slot) + (meal.mealTime.map { " · \($0)" } ?? "") + (meal.cooked ? " · \(L10n.t("week.cooked", language: sessionStore.language))" : ""))
                    .font(AppTheme.captionFont)
                    .foregroundStyle(AppTheme.accent)
                Spacer()
                if viewModel.canEditPlan {
                    Button(L10n.t("week.edit", language: sessionStore.language)) {
                        editingMeal = meal
                    }
                    .font(AppTheme.captionFont)
                    .disabled(!viewModel.canWrite)
                }
            }
            Text(meal.displayDish(language: sessionStore.language))
                .font(AppTheme.bodyFont)
                .foregroundStyle(AppTheme.text)
            if !meal.notesOriginal.isEmpty {
                Text(meal.displayNotes(language: sessionStore.language))
                    .font(AppTheme.captionFont)
                    .foregroundStyle(AppTheme.muted)
            }
            if meal.translationFailed {
                Text(L10n.t("week.untranslated", language: sessionStore.language))
                    .font(AppTheme.captionFont)
                    .foregroundStyle(AppTheme.warning)
            }
            Button(meal.cooked ? L10n.t("week.mark_uncooked", language: sessionStore.language) : L10n.t("week.mark_cooked", language: sessionStore.language)) {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                Task { await viewModel.toggleMeal(meal) }
            }
            .font(AppTheme.captionFont)
            .disabled(!viewModel.canWrite || viewModel.isSaving)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(meal.cooked ? Color(red: 232 / 255, green: 246 / 255, blue: 238 / 255) : AppTheme.card)
        .animation(.easeInOut(duration: 0.25), value: meal.cooked)
        .overlay(alignment: .leading) {
            Rectangle().fill(AppTheme.accent).frame(width: 4)
        }
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var tasksSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text(L10n.t("week.tasks", language: sessionStore.language))
                    .font(AppTheme.headingFont)
                    .foregroundStyle(AppTheme.accent)
                Spacer()
                if viewModel.canEditPlan {
                    PlusCircleButton(
                        accessibilityLabel: L10n.t("week.add_task", language: sessionStore.language),
                        enabled: viewModel.canWrite && !viewModel.isSaving
                    ) {
                        showAddTask = true
                    }
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                if viewModel.selectedTasks.isEmpty {
                    EmptyDayCard(
                        message: L10n.t("week.no_tasks", language: sessionStore.language),
                        actionTitle: viewModel.canEditPlan ? L10n.t("week.add_first_task", language: sessionStore.language) : nil,
                        enabled: viewModel.canWrite && !viewModel.isSaving
                    ) {
                        showAddTask = true
                    }
                }
                ForEach(Array(viewModel.selectedTasks.enumerated()), id: \.element.id) { index, task in
                    taskRow(task)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .modifier(RowReorderModifier(
                            itemId: task.id,
                            draggingId: draggingId,
                            offset: rowOffset(itemId: task.id, index: index, ids: viewModel.selectedTasks.map(\.id)),
                            onHeight: { rowHeights[task.id] = $0 }
                        ))
                        .highPriorityGesture(cardDragGesture(
                            itemId: task.id,
                            ids: viewModel.selectedTasks.map(\.id),
                            isMeal: false
                        ))
                }
            }
            .id(viewModel.selectedDate)
            .transition(.opacity.combined(with: .move(edge: .top)))
        }
        .animation(.easeInOut(duration: 0.25), value: viewModel.selectedDate)
        .animation(.spring(response: 0.35, dampingFraction: 0.82), value: viewModel.selectedTasks.map(\.id))
    }

    private func taskRow(_ task: WeekTask) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Button {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                Task { await viewModel.toggleTask(task) }
            } label: {
                Image(systemName: task.completed ? "checkmark.square.fill" : "square")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(task.completed ? AppTheme.accent : AppTheme.header)
                    .scaleEffect(task.completed ? 1.08 : 1)
                    .animation(.spring(response: 0.28, dampingFraction: 0.55), value: task.completed)
            }
            .disabled(!viewModel.canWrite)

            VStack(alignment: .leading, spacing: 4) {
                Text(task.displayText(language: sessionStore.language))
                    .font(AppTheme.bodyFont)
                    .strikethrough(task.completed)
                    .foregroundStyle(task.completed ? AppTheme.muted : AppTheme.text)
                if task.translationFailed {
                    Text(L10n.t("week.untranslated", language: sessionStore.language))
                        .font(AppTheme.captionFont)
                        .foregroundStyle(AppTheme.warning)
                }
            }
            Spacer()
            if viewModel.canEditPlan {
                Button(L10n.t("week.edit", language: sessionStore.language)) {
                    editingTask = task
                }
                .font(AppTheme.captionFont)
                .disabled(!viewModel.canWrite)
                dragHandle
            }
        }
        .padding(14)
        .background(AppTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var notesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.t("week.notes", language: sessionStore.language))
                .font(AppTheme.headingFont)
                .foregroundStyle(AppTheme.accent)
            ForEach(viewModel.selectedNotes) { note in
                VStack(alignment: .leading, spacing: 4) {
                    Text(note.displayText(language: sessionStore.language))
                        .font(AppTheme.bodyFont)
                    if note.translationFailed {
                        Text(L10n.t("week.untranslated", language: sessionStore.language))
                            .font(AppTheme.captionFont)
                            .foregroundStyle(AppTheme.warning)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppTheme.warningBackground)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            TextField(L10n.t("week.note_placeholder", language: sessionStore.language), text: $noteText)
                .font(AppTheme.bodyFont)
                .padding(12)
                .background(AppTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .disabled(!viewModel.canWrite)
            Button(viewModel.isSaving ? L10n.t("week.saving", language: sessionStore.language) : L10n.t("week.add_note", language: sessionStore.language)) {
                Task {
                    if await viewModel.addNote(noteText) {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
                            noteText = ""
                        }
                    }
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(!viewModel.canWrite || viewModel.isSaving)
        }
    }

    private func weekdayLabel(_ index: Int) -> String {
        let keys = ["day.mon", "day.tue", "day.wed", "day.thu", "day.fri", "day.sat", "day.sun"]
        return L10n.t(keys[index], language: sessionStore.language)
    }

    private func dayNumber(_ iso: String) -> String {
        String(iso.suffix(2))
    }

    private func slotLabel(_ slot: MealSlot) -> String {
        L10n.t("meal.\(slot.rawValue)", language: sessionStore.language)
    }

    private var dragHandle: some View {
        Image(systemName: "line.3.horizontal")
            .font(.system(size: 16, weight: .bold))
            .foregroundStyle(AppTheme.muted)
            .accessibilityLabel(L10n.t("week.drag", language: sessionStore.language))
    }

    private var dragTargetIndex: Int {
        guard draggingId != nil, !dragIds.isEmpty else { return dragFromIndex }
        let heights = dragIds.map { rowHeights[$0] ?? 72 }
        return WeekViewModel.reorderDropIndex(
            from: dragFromIndex,
            dragOffset: dragOffset,
            heights: heights,
            spacing: rowSpacing
        )
    }

    private func rowOffset(itemId: String, index: Int, ids: [String]) -> CGFloat {
        guard draggingId != nil, ids == dragIds else { return 0 }
        if itemId == draggingId { return dragOffset }
        let draggedHeight = rowHeights[draggingId ?? ""] ?? 72
        let target = dragTargetIndex
        if dragFromIndex < target, index > dragFromIndex, index <= target {
            return -(draggedHeight + rowSpacing)
        }
        if dragFromIndex > target, index < dragFromIndex, index >= target {
            return draggedHeight + rowSpacing
        }
        return 0
    }

    private func cardDragGesture(itemId: String, ids: [String], isMeal: Bool) -> some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .onChanged { value in
                guard viewModel.canEditPlan, viewModel.canWrite else { return }
                if draggingId == nil {
                    draggingId = itemId
                    dragFromIndex = ids.firstIndex(of: itemId) ?? 0
                    dragIds = ids
                }
                guard draggingId == itemId else { return }
                dragOffset = value.translation.height
            }
            .onEnded { value in
                defer {
                    draggingId = nil
                    dragOffset = 0
                    dragIds = []
                }
                guard viewModel.canWrite,
                      draggingId == itemId,
                      let from = ids.firstIndex(of: itemId) else { return }
                let heights = ids.map { rowHeights[$0] ?? 72 }
                let target = WeekViewModel.reorderDropIndex(
                    from: from,
                    dragOffset: value.translation.height,
                    heights: heights,
                    spacing: rowSpacing
                )
                guard target != from, ids.indices.contains(target) else { return }
                let targetId = ids[target]
                Task {
                    if isMeal {
                        await viewModel.reorderMeals(moving: itemId, onto: targetId)
                    } else {
                        await viewModel.reorderTasks(moving: itemId, onto: targetId)
                    }
                }
            }
    }
}

private struct PlusCircleButton: View {
    let accessibilityLabel: String
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "plus")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(AppTheme.accent.opacity(enabled ? 1 : 0.45))
                .clipShape(Circle())
                .frame(width: 44, height: 44)
        }
        .buttonStyle(PlusCirclePressStyle())
        .disabled(!enabled)
        .accessibilityLabel(accessibilityLabel)
    }
}

private struct PlusCirclePressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

private struct EmptyDayCard: View {
    let message: String
    let actionTitle: String?
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(message)
                .font(AppTheme.bodyFont)
                .foregroundStyle(AppTheme.muted)
            if let actionTitle {
                Button(action: action) {
                    HStack(spacing: 8) {
                        Image(systemName: "plus")
                            .font(.system(size: 14, weight: .bold))
                        Text(actionTitle)
                            .font(AppTheme.captionFont)
                    }
                    .foregroundStyle(AppTheme.accent)
                }
                .disabled(!enabled)
                .opacity(enabled ? 1 : 0.45)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.card)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(AppTheme.accent.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
        )
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

private struct RowReorderModifier: ViewModifier {
    let itemId: String
    let draggingId: String?
    let offset: CGFloat
    let onHeight: (CGFloat) -> Void

    func body(content: Content) -> some View {
        content
            .background(
                GeometryReader { geo in
                    Color.clear
                        .onAppear { onHeight(geo.size.height) }
                        .onChange(of: geo.size.height) { _, height in
                            onHeight(height)
                        }
                }
            )
            .offset(y: offset)
            .zIndex(draggingId == itemId ? 1 : 0)
            .animation(.spring(response: 0.28, dampingFraction: 0.86), value: offset)
    }
}

private struct TaskEditorSheet: View {
    @EnvironmentObject private var sessionStore: SessionStore
    @ObservedObject var viewModel: WeekViewModel
    let task: WeekTask?
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var repeatsWeekly = false
    @State private var repeatDays = Array(repeating: false, count: 7)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    EditorTextField(
                        placeholder: L10n.t("week.task_placeholder", language: sessionStore.language),
                        text: $text
                    )
                    Toggle(L10n.t("week.repeats_weekly", language: sessionStore.language), isOn: $repeatsWeekly)
                        .font(AppTheme.bodyFont)
                        .tint(AppTheme.accent)
                        .padding(14)
                        .background(AppTheme.card)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    if repeatsWeekly {
                        VStack(spacing: 8) {
                            ForEach(0..<7, id: \.self) { index in
                                Toggle(weekdayName(index), isOn: $repeatDays[index])
                                    .font(AppTheme.captionFont)
                                    .tint(AppTheme.accent)
                            }
                        }
                        .padding(14)
                        .background(AppTheme.card)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    if let error = viewModel.errorMessage {
                        Text(error)
                            .font(AppTheme.captionFont)
                            .foregroundStyle(.red)
                    }
                    Button(viewModel.isSaving ? L10n.t("week.saving", language: sessionStore.language) : L10n.t("common.save", language: sessionStore.language)) {
                        Task { await save() }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!canSave)
                    if task != nil {
                        Button(L10n.t("week.delete_task", language: sessionStore.language), role: .destructive) {
                            Task {
                                if let task, await viewModel.deleteTask(task) {
                                    dismiss()
                                }
                            }
                        }
                        .font(AppTheme.captionFont)
                        .frame(maxWidth: .infinity)
                        .disabled(!viewModel.canWrite)
                    }
                }
                .padding(16)
            }
            .background(AppTheme.background)
            .navigationTitle(task == nil ? L10n.t("week.add_task", language: sessionStore.language) : L10n.t("week.edit", language: sessionStore.language))
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(AppTheme.header, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.t("common.cancel", language: sessionStore.language)) { dismiss() }
                        .foregroundStyle(.white)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(viewModel.isSaving ? L10n.t("week.saving", language: sessionStore.language) : L10n.t("common.save", language: sessionStore.language)) {
                        Task { await save() }
                    }
                    .foregroundStyle(.white)
                    .disabled(!canSave)
                }
            }
            .onAppear {
                if let task {
                    text = task.originalText
                    repeatsWeekly = task.repeatsWeekly ?? false
                    if let days = task.repeatDays, days.count == 7 {
                        repeatDays = days
                    } else {
                        let index = WeekCalendar.weekdayIndexMonday0(for: viewModel.selectedDate)
                        repeatDays[index] = true
                    }
                } else {
                    let index = WeekCalendar.weekdayIndexMonday0(for: viewModel.selectedDate)
                    repeatDays[index] = true
                }
            }
        }
        .presentationBackground(AppTheme.background)
    }

    private var canSave: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && viewModel.canWrite && !viewModel.isSaving
    }

    private func save() async {
        if await viewModel.saveTask(id: task?.id, text: text, repeatsWeekly: repeatsWeekly, repeatDays: repeatDays) {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            dismiss()
        }
    }

    private func weekdayName(_ index: Int) -> String {
        let keys = ["day.mon", "day.tue", "day.wed", "day.thu", "day.fri", "day.sat", "day.sun"]
        return L10n.t(keys[index], language: sessionStore.language)
    }
}

private struct MealEditorSheet: View {
    @EnvironmentObject private var sessionStore: SessionStore
    @ObservedObject var viewModel: WeekViewModel
    let meal: WeekMeal?
    @Environment(\.dismiss) private var dismiss
    @State private var slot: MealSlot = .dinner
    @State private var dish = ""
    @State private var notes = ""
    @State private var mealTime = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(L10n.t("week.meals", language: sessionStore.language))
                        .font(AppTheme.captionFont)
                        .foregroundStyle(AppTheme.accent)
                    HStack(spacing: 8) {
                        slotChip(.breakfast)
                        slotChip(.lunch)
                        slotChip(.dinner)
                    }
                    EditorTextField(
                        placeholder: L10n.t("week.dish_placeholder", language: sessionStore.language),
                        text: $dish
                    )
                    EditorTextField(
                        placeholder: L10n.t("week.meal_notes_placeholder", language: sessionStore.language),
                        text: $notes
                    )
                    EditorTextField(
                        placeholder: L10n.t("week.meal_time_placeholder", language: sessionStore.language),
                        text: $mealTime
                    )
                    if let error = viewModel.errorMessage {
                        Text(error)
                            .font(AppTheme.captionFont)
                            .foregroundStyle(.red)
                    }
                    Button(viewModel.isSaving ? L10n.t("week.saving", language: sessionStore.language) : L10n.t("common.save", language: sessionStore.language)) {
                        Task { await save() }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!canSave)
                    if meal != nil {
                        Button(L10n.t("week.delete_meal", language: sessionStore.language), role: .destructive) {
                            Task {
                                if let meal, await viewModel.deleteMeal(meal) {
                                    dismiss()
                                }
                            }
                        }
                        .font(AppTheme.captionFont)
                        .frame(maxWidth: .infinity)
                        .disabled(!viewModel.canWrite)
                    }
                }
                .padding(16)
            }
            .background(AppTheme.background)
            .navigationTitle(meal == nil ? L10n.t("week.add_meal", language: sessionStore.language) : L10n.t("week.edit", language: sessionStore.language))
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(AppTheme.header, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.t("common.cancel", language: sessionStore.language)) { dismiss() }
                        .foregroundStyle(.white)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(viewModel.isSaving ? L10n.t("week.saving", language: sessionStore.language) : L10n.t("common.save", language: sessionStore.language)) {
                        Task { await save() }
                    }
                    .foregroundStyle(.white)
                    .disabled(!canSave)
                }
            }
            .onAppear {
                if let meal {
                    slot = meal.slot
                    dish = meal.dishOriginal
                    notes = meal.notesOriginal
                    mealTime = meal.mealTime ?? ""
                }
            }
        }
        .presentationBackground(AppTheme.background)
    }

    private var canSave: Bool {
        !dish.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && viewModel.canWrite && !viewModel.isSaving
    }

    private func save() async {
        if await viewModel.saveMeal(existing: meal, slot: slot, dish: dish, notes: notes, mealTime: mealTime) {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            dismiss()
        }
    }

    private func slotChip(_ value: MealSlot) -> some View {
        Button {
            if meal == nil {
                slot = value
            }
        } label: {
            Text(L10n.t("meal.\(value.rawValue)", language: sessionStore.language))
                .font(AppTheme.captionFont)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .foregroundStyle(slot == value ? Color.white : AppTheme.text)
                .background(slot == value ? AppTheme.header : AppTheme.dayIdle)
                .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .disabled(meal != nil)
    }
}

private struct EditorTextField: View {
    let placeholder: String
    @Binding var text: String

    var body: some View {
        TextField(placeholder, text: $text)
            .font(AppTheme.bodyFont)
            .foregroundStyle(AppTheme.text)
            .padding(14)
            .background(AppTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}
