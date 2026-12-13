import SwiftUI

/// Localized labels for the quarterly plan (Android `TaxQuarterlyUi`).
enum TaxPlanText {
    static let safeHarborPercent = 100
    static let safeHarborHighAgiPercent = 110

    static func mode(_ mode: QuarterlyMode) -> LocalizedStringKey {
        switch mode {
        case .actualYtd: return "tax.plan.mode.actual"
        case .safeHarbor: return "tax.plan.mode.safe"
        }
    }

    static func status(_ status: QuarterStatus) -> LocalizedStringKey {
        switch status {
        case .paid: return "tax.plan.status.paid"
        case .due: return "tax.plan.status.due"
        case .pastDue: return "tax.plan.status.pastDue"
        case .upcoming: return "tax.plan.status.upcoming"
        case .notRequired: return "tax.plan.status.notRequired"
        }
    }

    static func color(_ status: QuarterStatus) -> Color {
        switch status {
        case .paid: return .forestSuccess
        case .due: return .brandGold
        case .pastDue: return .forestError
        case .upcoming, .notRequired: return .forestTextSecondary
        }
    }

    /// "Apr 15" in the app language.
    static func shortDate(_ day: FinanceDate) -> String {
        DateUtils.string(day.noon(), template: "MMM d")
    }

    static func money(_ cents: Int64) -> String { Formatters.moneyPrecise(Double(cents) / 100) }
}

/// Quarterly 1040-ES plan: mode toggle, Q1–Q4 pills, next owed amount, "Record payment".
struct QuarterlyPlanCard: View {
    let plan: QuarterlyPlan
    let onMode: (QuarterlyMode) -> Void
    let onRecord: () -> Void
    let onSetPrior: () -> Void

    var body: some View {
        SoftCard {
            Text("tax.plan.title \(String(plan.taxYear))").font(.appHeadline)
            modePicker
            if plan.missingPriorYear {
                Text("tax.plan.missingPrior \(String(plan.taxYear - 1))")
                    .font(.appCaption)
                    .foregroundStyle(Color.brandGold)
                Button("tax.plan.setPrior", action: onSetPrior)
                    .font(.appBodyMedium)
                    .foregroundStyle(Color.brandGold)
                    .frame(minHeight: 44)
            } else if plan.notRequired {
                Text("tax.plan.notRequired")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            } else {
                planBody
            }
            if plan.mode == .safeHarbor {
                Text("tax.plan.safeHint \(TaxPlanText.safeHarborPercent) \(TaxPlanText.safeHarborHighAgiPercent)")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            }
            SoftButton(title: "tax.plan.record", systemImage: "checkmark.circle", action: onRecord)
                .accessibilityIdentifier("taxRecordPayment")
        }
        .accessibilityIdentifier("taxQuarterlyPlan")
    }

    private var modePicker: some View {
        Picker("tax.profile.quarterly", selection: Binding(get: { plan.mode }, set: onMode)) {
            ForEach(QuarterlyMode.allCases, id: \.self) { mode in
                Text(TaxPlanText.mode(mode)).tag(mode)
            }
        }
        .pickerStyle(.segmented)
    }

    @ViewBuilder
    private var planBody: some View {
        HStack(spacing: 6) {
            ForEach(plan.quarters, id: \.quarter) { quarter in
                QuarterPill(quarter: quarter)
            }
        }
        if let next = plan.focus, next.owedCents > 0 {
            let owed = TaxPlanText.money(next.owedCents)
            let due = TaxPlanText.shortDate(next.dueDate)
            Text("tax.plan.next \(next.quarter) \(owed) \(due)")
                .font(.appBodyMedium)
                .foregroundStyle(next.status == .pastDue ? Color.forestError : Color.forestText)
        } else {
            Text("tax.plan.allPaid").font(.appBodyMedium)
        }
        let paid = TaxPlanText.money(plan.paidCents)
        let target = TaxPlanText.money(plan.targetCents)
        Text("tax.plan.paidOf \(paid) \(target)")
            .font(.appCaption)
            .foregroundStyle(Color.forestTextSecondary)
    }
}

private struct QuarterPill: View {
    let quarter: QuarterPlan

    var body: some View {
        let color = TaxPlanText.color(quarter.status)
        let shown = quarter.status == .paid ? quarter.paidCents : quarter.owedCents
        VStack(spacing: 2) {
            Text(verbatim: "Q\(quarter.quarter)").font(.appCaptionMedium).foregroundStyle(Color.forestText)
            Text(verbatim: TaxPlanText.shortDate(quarter.dueDate))
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
            Text(TaxPlanText.status(quarter.status)).font(.appCaption).foregroundStyle(color).lineLimit(1)
            Text(verbatim: TaxPlanText.money(shown)).font(.appCaption).foregroundStyle(Color.forestText).lineLimit(1)
        }
        .minimumScaleFactor(0.7)
        .padding(.vertical, 8)
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity)
        .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(color.opacity(0.6), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}

/// Cash-basis note under Income: paychecks that crossed the year boundary versus Salary.
struct YearShiftNote: View {
    let shifts: YearShifts
    let year: Int

    var body: some View {
        let shown = String(year)
        if shifts.movedOutCount > 0 {
            let amount = TaxPlanText.money(shifts.movedOutCents)
            Text("tax.shift.out \(shifts.movedOutCount) \(amount) \(shown)")
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
        }
        if shifts.movedInCount > 0 {
            let amount = TaxPlanText.money(shifts.movedInCents)
            Text("tax.shift.in \(shifts.movedInCount) \(amount) \(shown)")
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
        }
    }
}

/// Dollar field for last year's total tax. Blank clears it; unparsable text is ignored.
struct PriorYearTaxField: View {
    let label: LocalizedStringKey
    let cents: Int64?
    let onChange: (Int64?) -> Void
    @State private var text = ""

    var body: some View {
        TextField(label, text: $text)
            .keyboardType(.decimalPad)
            .font(.appNumber)
            .padding(Spacing.tight)
            .frame(minHeight: 48)
            .background(Color.forestSurfaceMuted, in: RoundedRectangle(cornerRadius: 10))
            .onAppear { text = cents.map { MoneyCents(cents: $0).formatPlain() } ?? "" }
            .onChange(of: text) { _, raw in
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty {
                    onChange(nil)
                } else if let dollars = DecimalInput.parse(trimmed, kind: .amount), dollars >= 0 {
                    onChange(MoneyCents.fromDollars(dollars).cents)
                }
            }
            .accessibilityIdentifier("taxPriorYearTax")
    }
}

/// Record a 1040-ES payment for the year on screen, and the list of recorded ones.
struct RecordPaymentSheet: View {
    @Environment(\.dismiss) private var dismiss
    let taxYear: Int
    let plan: QuarterlyPlan?
    let payments: [TaxPayment]
    let onSave: (Int, Int64, FinanceDate, String) -> Void
    let onDelete: (String) -> Void

    @State private var quarter = 1
    @State private var amount = ""
    @State private var paidOn = Date()
    @State private var note = ""
    @State private var invalid = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.tight) {
                    Text("tax.payment.quarter").font(.appHeadline)
                    Picker("tax.payment.quarter", selection: $quarter) {
                        ForEach(1...4, id: \.self) { value in
                            Text(verbatim: "Q\(value)").tag(value)
                        }
                    }
                    .pickerStyle(.segmented)
                    field("tax.payment.amount", text: $amount)
                        .keyboardType(.decimalPad)
                        .accessibilityIdentifier("taxPaymentAmount")
                    DatePicker("tax.payment.date", selection: $paidOn, in: ...Date(), displayedComponents: .date)
                        .font(.appBody)
                        .tint(Color.brandGold)
                        .frame(minHeight: 48)
                    field("tax.payment.note", text: $note)
                    if invalid {
                        Text("tax.payment.invalid")
                            .font(.appCaption)
                            .foregroundStyle(Color.forestError)
                    }
                    SoftButton(title: "tax.payment.save", systemImage: "tray.and.arrow.down") { save() }
                        .accessibilityIdentifier("taxPaymentSave")
                    recorded
                }
                .padding(Spacing.standard)
            }
            .forestBackground()
            .navigationTitle(Text("tax.payment.title \(String(taxYear))"))
            .navigationBarTitleDisplayMode(.inline)
            .keyboardDismissable()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("tax.profile.done") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .onAppear(perform: prefill)
    }

    private func field(_ title: LocalizedStringKey, text: Binding<String>) -> some View {
        TextField(title, text: text)
            .font(.appBody)
            .padding(Spacing.tight)
            .frame(minHeight: 48)
            .background(Color.forestSurfaceMuted, in: RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder
    private var recorded: some View {
        let mine = payments
            .filter { $0.taxYear == taxYear }
            .sorted { ($0.quarter, $0.paidDate) < ($1.quarter, $1.paidDate) }
        if !mine.isEmpty {
            Text("tax.payments.recorded \(String(taxYear))")
                .font(.appHeadline)
                .padding(.top, Spacing.standard)
            ForEach(mine) { payment in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        let amount = TaxPlanText.money(payment.amountCents)
                        Text("tax.payment.row \(payment.quarter) \(payment.paidDate) \(amount)").font(.appBody)
                        if !payment.confirmationNote.isEmpty {
                            Text(verbatim: payment.confirmationNote)
                                .font(.appCaption)
                                .foregroundStyle(Color.forestTextSecondary)
                        }
                    }
                    Spacer()
                    Button("tax.payment.delete", role: .destructive) { onDelete(payment.id) }
                        .font(.appBodyMedium)
                        .frame(minHeight: 44)
                }
            }
        }
    }

    private func prefill() {
        let suggested = plan?.focus
        quarter = suggested?.quarter ?? 1
        if let owed = suggested?.owedCents, owed > 0 {
            amount = MoneyCents(cents: owed).formatPlain()
        }
    }

    private func save() {
        let cents = DecimalInput.parse(amount, kind: .amount).map { MoneyCents.fromDollars($0).cents } ?? 0
        let day = FinanceDate.of(date: paidOn)
        invalid = cents <= 0 || day > FinanceDate.of(date: Date())
        guard !invalid else { return }
        onSave(quarter, cents, day, note)
        amount = ""
        note = ""
    }
}
