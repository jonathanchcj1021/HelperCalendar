import PhotosUI
import SwiftUI
import UIKit

struct SalaryView: View {
    @EnvironmentObject private var sessionStore: SessionStore
    @StateObject private var viewModel = SalaryViewModel()
    @State private var editingMonth: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header
                if viewModel.isOffline {
                    Text(L10n.t("error.offline", language: sessionStore.language))
                        .font(AppTheme.captionFont)
                        .foregroundStyle(AppTheme.warning)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(AppTheme.warningBackground)
                }
                yearSwitcher
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(viewModel.months, id: \.self) { month in
                            monthCard(month)
                        }
                        if let error = viewModel.errorMessage {
                            Text(error)
                                .font(AppTheme.captionFont)
                                .foregroundStyle(.red)
                        }
                    }
                    .padding(16)
                }
            }
            .background(AppTheme.background)
            .navigationBarHidden(true)
            .sheet(item: Binding(
                get: { editingMonth.map { SalaryMonthItem(id: $0) } },
                set: { editingMonth = $0?.id }
            )) { item in
                SalaryEditorSheet(viewModel: viewModel, payMonth: item.id)
                    .environmentObject(sessionStore)
            }
            .task {
                await viewModel.loadYear()
            }
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.t("salary.title", language: sessionStore.language))
                    .font(AppTheme.titleFont)
                    .foregroundStyle(.white)
                Text(L10n.t("salary.subtitle", language: sessionStore.language))
                    .font(AppTheme.captionFont)
                    .foregroundStyle(Color.white.opacity(0.8))
            }
            Spacer()
        }
        .padding(20)
        .background(AppTheme.header)
    }

    private var yearSwitcher: some View {
        HStack {
            Button {
                Task { await viewModel.changeYear(-1) }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 18, weight: .bold))
            }
            Spacer()
            Text(String(viewModel.year))
                .font(AppTheme.headingFont)
                .foregroundStyle(AppTheme.text)
            Spacer()
            Button {
                Task { await viewModel.changeYear(1) }
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 18, weight: .bold))
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private func monthCard(_ month: String) -> some View {
        let payment = viewModel.payment(for: month)
        return Button {
            editingMonth = month
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text(monthLabel(month))
                    .font(AppTheme.headingFont)
                    .foregroundStyle(AppTheme.header)
                if let payment {
                    Text("HK$ \(payment.amountHkd)")
                        .font(AppTheme.bodyFont)
                        .foregroundStyle(AppTheme.text)
                    Text("\(L10n.t("salary.paid_on", language: sessionStore.language)) \(payment.paidOn) · \(payment.receipts.count) \(L10n.t("salary.photos", language: sessionStore.language))")
                        .font(AppTheme.captionFont)
                        .foregroundStyle(AppTheme.muted)
                } else {
                    Text(L10n.t("salary.unrecorded", language: sessionStore.language))
                        .font(AppTheme.bodyFont)
                        .foregroundStyle(AppTheme.muted)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
    }

    private func monthLabel(_ month: String) -> String {
        let parts = month.split(separator: "-")
        guard parts.count == 2, let monthNumber = Int(parts[1]) else { return month }
        if sessionStore.language == .zhHant {
            return "\(monthNumber)月"
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        return formatter.monthSymbols[monthNumber - 1]
    }
}

private struct SalaryMonthItem: Identifiable {
    let id: String
}

private struct SalaryEditorSheet: View {
    @EnvironmentObject private var sessionStore: SessionStore
    @ObservedObject var viewModel: SalaryViewModel
    let payMonth: String
    @Environment(\.dismiss) private var dismiss
    @State private var amount = ""
    @State private var paidOn = WeekCalendar.todayString()
    @State private var note = ""
    @State private var pickerItem: PhotosPickerItem?

    var body: some View {
        NavigationStack {
            Form {
                TextField(L10n.t("salary.amount", language: sessionStore.language), text: $amount)
                    .keyboardType(.decimalPad)
                TextField(L10n.t("salary.paid_on", language: sessionStore.language), text: $paidOn)
                TextField(L10n.t("salary.note", language: sessionStore.language), text: $note)
                if let payment = viewModel.payment(for: payMonth) {
                    receiptSection(payment)
                } else {
                    Text(L10n.t("salary.save_before_upload", language: sessionStore.language))
                        .font(AppTheme.captionFont)
                        .foregroundStyle(AppTheme.muted)
                }
                if let error = viewModel.errorMessage {
                    Text(error)
                        .font(AppTheme.captionFont)
                        .foregroundStyle(.red)
                }
                if viewModel.payment(for: payMonth) != nil {
                    Button(L10n.t("salary.delete", language: sessionStore.language), role: .destructive) {
                        Task {
                            if await viewModel.deletePayment(payMonth: payMonth) {
                                dismiss()
                            }
                        }
                    }
                }
            }
            .navigationTitle(payMonth)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.t("common.cancel", language: sessionStore.language)) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(viewModel.isSaving ? L10n.t("week.saving", language: sessionStore.language) : L10n.t("common.save", language: sessionStore.language)) {
                        Task {
                            if await viewModel.savePayment(payMonth: payMonth, amount: amount, paidOn: paidOn, note: note) {
                                UINotificationFeedbackGenerator().notificationOccurred(.success)
                            }
                        }
                    }
                    .disabled(amount.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || viewModel.isSaving)
                }
            }
            .onAppear {
                if let payment = viewModel.payment(for: payMonth) {
                    amount = payment.amountHkd
                    paidOn = payment.paidOn
                    note = payment.note
                }
            }
            .onChange(of: pickerItem) { _, item in
                guard let item else { return }
                Task { await upload(item) }
            }
        }
    }

    @ViewBuilder
    private func receiptSection(_ payment: SalaryPayment) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.t("salary.receipts", language: sessionStore.language))
                .font(AppTheme.captionFont)
            ScrollView(.horizontal) {
                HStack {
                    ForEach(payment.receipts) { receipt in
                        ZStack(alignment: .topTrailing) {
                            AsyncImage(url: URL(string: receipt.url)) { image in
                                image.resizable().scaledToFill()
                            } placeholder: {
                                AppTheme.dayIdle
                            }
                            .frame(width: 72, height: 72)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            Button {
                                Task { await viewModel.deleteReceipt(receipt) }
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.white, .red)
                            }
                        }
                    }
                    if payment.receipts.count < 5 {
                        PhotosPicker(selection: $pickerItem, matching: .images) {
                            Image(systemName: "plus")
                                .frame(width: 72, height: 72)
                                .background(AppTheme.dayIdle)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
            }
        }
    }

    private func upload(_ item: PhotosPickerItem) async {
        guard let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data),
              let jpeg = image.jpegData(compressionQuality: 0.82) else { return }
        _ = await viewModel.uploadReceipt(
            payMonth: payMonth,
            data: jpeg,
            contentType: "image/jpeg",
            fileName: "receipt.jpg"
        )
        pickerItem = nil
    }
}
