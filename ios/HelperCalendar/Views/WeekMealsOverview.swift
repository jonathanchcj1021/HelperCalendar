import SwiftUI

struct WeekMealsOverview: View {
    @EnvironmentObject private var sessionStore: SessionStore
    @ObservedObject var viewModel: WeekViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var showCopy = false
    @State private var sourceDates: Set<String> = []
    @State private var targetDates: Set<String> = []
    @State private var copyError: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(Array(viewModel.weekDates.enumerated()), id: \.offset) { index, date in
                        dayCard(index: index, date: date)
                    }
                    if viewModel.canEditPlan {
                        Button(L10n.t("week.copy_meals", language: sessionStore.language)) {
                            sourceDates = []
                            targetDates = []
                            copyError = nil
                            showCopy = true
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(!viewModel.canWrite || viewModel.isSaving)
                    }
                }
                .padding(16)
            }
            .background(AppTheme.background)
            .navigationTitle(L10n.t("week.overview", language: sessionStore.language))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.t("week.close", language: sessionStore.language)) { dismiss() }
                }
            }
            .sheet(isPresented: $showCopy) {
                copySheet
            }
        }
    }

    private func dayCard(index: Int, date: String) -> some View {
        let meals = viewModel.meals(on: date)
        return VStack(alignment: .leading, spacing: 8) {
            Text("\(weekdayLabel(index)) \(date.suffix(2))")
                .font(AppTheme.headingFont)
                .foregroundStyle(AppTheme.accent)
            if meals.isEmpty {
                Text(L10n.t("week.no_meals", language: sessionStore.language))
                    .font(AppTheme.captionFont)
                    .foregroundStyle(AppTheme.muted)
            } else {
                ForEach(meals) { meal in
                    Text("\(slotLabel(meal.slot))  \(meal.displayDish(language: sessionStore.language))")
                        .font(AppTheme.bodyFont)
                        .foregroundStyle(AppTheme.text)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var copySheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(L10n.t("week.copy_source", language: sessionStore.language))
                        .font(AppTheme.headingFont)
                    dayPicker(selection: $sourceDates)
                    Text(L10n.t("week.copy_target", language: sessionStore.language))
                        .font(AppTheme.headingFont)
                    dayPicker(selection: $targetDates)
                    if let pairs = WeekViewModel.pairCopyDates(
                        sourceDates: Array(sourceDates),
                        targetDates: Array(targetDates)
                    ) {
                        ForEach(pairs, id: \.target) { pair in
                            Text("\(pair.source) → \(pair.target)")
                                .font(AppTheme.captionFont)
                                .foregroundStyle(AppTheme.text)
                        }
                    }
                    Text(L10n.t("week.copy_replace_hint", language: sessionStore.language))
                        .font(AppTheme.captionFont)
                        .foregroundStyle(AppTheme.warning)
                    if let copyError {
                        Text(copyError)
                            .font(AppTheme.captionFont)
                            .foregroundStyle(.red)
                    }
                    Button(L10n.t("week.copy_confirm", language: sessionStore.language)) {
                        Task { await confirmCopy() }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!canConfirmCopy)
                }
                .padding(16)
            }
            .navigationTitle(L10n.t("week.copy_meals", language: sessionStore.language))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.t("common.cancel", language: sessionStore.language)) { showCopy = false }
                }
            }
        }
    }

    private var canConfirmCopy: Bool {
        viewModel.canWrite && !viewModel.isSaving &&
            WeekViewModel.pairCopyDates(sourceDates: Array(sourceDates), targetDates: Array(targetDates)) != nil
    }

    private func confirmCopy() async {
        let sources = Array(sourceDates)
        let targets = Array(targetDates)
        guard WeekViewModel.pairCopyDates(sourceDates: sources, targetDates: targets) != nil else {
            copyError = L10n.t("week.copy_invalid", language: sessionStore.language)
            return
        }
        if await viewModel.copyMeals(sourceDates: sources, targetDates: targets) {
            showCopy = false
        } else {
            copyError = viewModel.errorMessage ?? L10n.t("error.save_failed", language: sessionStore.language)
        }
    }

    private func dayPicker(selection: Binding<Set<String>>) -> some View {
        HStack(spacing: 6) {
            ForEach(Array(viewModel.weekDates.enumerated()), id: \.offset) { index, date in
                let selected = selection.wrappedValue.contains(date)
                Button {
                    if selected {
                        selection.wrappedValue.remove(date)
                    } else {
                        selection.wrappedValue.insert(date)
                    }
                } label: {
                    Text(weekdayLabel(index))
                        .font(AppTheme.captionFont)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .foregroundStyle(selected ? Color.white : AppTheme.text)
                        .background(selected ? AppTheme.header : AppTheme.dayIdle)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }
        }
    }

    private func weekdayLabel(_ index: Int) -> String {
        let keys = ["day.mon", "day.tue", "day.wed", "day.thu", "day.fri", "day.sat", "day.sun"]
        return L10n.t(keys[index], language: sessionStore.language)
    }

    private func slotLabel(_ slot: MealSlot) -> String {
        L10n.t("meal.\(slot.rawValue)", language: sessionStore.language)
    }
}
