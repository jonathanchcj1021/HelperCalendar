import SwiftUI

struct ProgressViewScreen: View {
    @EnvironmentObject private var sessionStore: SessionStore
    @StateObject private var viewModel = WeekViewModel()

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header
                if viewModel.isOffline {
                    Text(L10n.t("error.offline_cached", language: sessionStore.language))
                        .font(AppTheme.captionFont)
                        .foregroundStyle(AppTheme.warning)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(AppTheme.warningBackground)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Text(progressIntro)
                            .font(AppTheme.bodyFont)
                            .foregroundStyle(AppTheme.text)
                        ForEach(viewModel.weekDates, id: \.self) { date in
                            dayProgress(date)
                        }
                    }
                    .padding(16)
                }
            }
            .background(AppTheme.background)
            .navigationBarHidden(true)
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
            Text(L10n.t("progress.title", language: sessionStore.language))
                .font(AppTheme.titleFont)
                .foregroundStyle(.white)
            Spacer()
        }
        .padding(20)
        .background(AppTheme.header)
    }

    private var progressIntro: String {
        viewModel.role == .helper
            ? L10n.t("progress.helper_intro", language: sessionStore.language)
            : L10n.t("progress.family_intro", language: sessionStore.language)
    }

    private func dayProgress(_ date: String) -> some View {
        let tasks = viewModel.tasks.filter { $0.date == date }
        let meals = viewModel.meals.filter { $0.date == date }
        let notes = viewModel.notes.filter { $0.noteDate == date }
        let doneTasks = tasks.filter(\.completed).count
        let cookedMeals = meals.filter(\.cooked).count
        return VStack(alignment: .leading, spacing: 8) {
            Text(WeekCalendar.progressLabel(for: date, language: sessionStore.language))
                .font(AppTheme.headingFont)
                .foregroundStyle(AppTheme.header)
            Text("\(L10n.t("week.tasks", language: sessionStore.language)): \(doneTasks)/\(tasks.count)")
                .font(AppTheme.bodyFont)
            Text("\(L10n.t("week.cooked", language: sessionStore.language)): \(cookedMeals)/\(meals.count)")
                .font(AppTheme.bodyFont)
            ForEach(notes) { note in
                VStack(alignment: .leading, spacing: 4) {
                    Text(note.displayText(language: sessionStore.language))
                        .font(AppTheme.captionFont)
                    if note.translationFailed {
                        Text(L10n.t("week.untranslated", language: sessionStore.language))
                            .font(AppTheme.captionFont)
                            .foregroundStyle(AppTheme.warning)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppTheme.warningBackground)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}
