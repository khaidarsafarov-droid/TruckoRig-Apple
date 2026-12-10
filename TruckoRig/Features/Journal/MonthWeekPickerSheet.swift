import SwiftUI

/// "Choose month": year stepper, month chips, then the whole month or one reporting week
/// inside it (Android `HomeMonthWeekPickerDialog`).
struct MonthWeekPickerSheet: View {

    let week: TruckingWeek
    let availableYears: [Int]
    let selectedWeek: WeekRef?
    var onSelectMonth: (Date) -> Void
    var onSelectWeek: (WeekRef) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var year: Int
    @State private var month: Int

    private let todayYear: Int
    private let todayMonth: Int

    init(
        week: TruckingWeek,
        availableYears: [Int],
        initialMonth: Date,
        selectedWeek: WeekRef?,
        onSelectMonth: @escaping (Date) -> Void,
        onSelectWeek: @escaping (WeekRef) -> Void
    ) {
        self.week = week
        self.availableYears = availableYears
        self.selectedWeek = selectedWeek
        self.onSelectMonth = onSelectMonth
        self.onSelectWeek = onSelectWeek
        let calendar = week.calendar
        let today = calendar.dateComponents([.year, .month], from: Date())
        todayYear = today.year ?? 2026
        todayMonth = today.month ?? 1
        let initial = calendar.dateComponents([.year, .month], from: initialMonth)
        _year = State(initialValue: initial.year ?? todayYear)
        _month = State(initialValue: initial.month ?? todayMonth)
    }

    private var calendar: Calendar { week.calendar }

    private var bounds: ClosedRange<Int> {
        MonthWeekPicker.yearBounds(availableYears: availableYears, todayYear: todayYear, initialYear: year)
    }

    private var months: [Int] {
        MonthWeekPicker.months(year: year, todayYear: todayYear, todayMonth: todayMonth)
    }

    private var weeks: [WeekRef] {
        MonthWeekPicker.weeks(year: year, month: month, week: week)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.standard) {
                    yearStepper
                    Text("journal.monthPicker.months")
                        .font(.appCaptionMedium)
                        .foregroundStyle(Color.forestTextSecondary)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                        ForEach(months, id: \.self) { item in
                            chip(monthName(item), selected: item == month) { month = item }
                        }
                    }
                    Text("journal.monthPicker.weeks")
                        .font(.appCaptionMedium)
                        .foregroundStyle(Color.forestTextSecondary)
                        .padding(.top, 4)
                    chip(String(localized: "journal.monthPicker.whole"), selected: false) {
                        if let first = calendar.date(from: DateComponents(year: year, month: month, day: 1)) {
                            onSelectMonth(first)
                        }
                        dismiss()
                    }
                    ForEach(Array(weeks.enumerated()), id: \.offset) { index, ref in
                        chip(weekLabel(ref, index: index), selected: ref == selectedWeek) {
                            onSelectWeek(ref)
                            dismiss()
                        }
                    }
                    spillNote
                    SoftButton(title: "journal.calendar.close") { dismiss() }
                        .accessibilityIdentifier("qa.calendar.close")
                        .padding(.top, 8)
                }
                .padding(Spacing.section)
                .padReadable(maxWidth: 520)
            }
            .forestBackground()
            .navigationTitle("journal.monthPicker.title")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: year) { _, _ in
                if !months.contains(month) { month = months.last ?? 1 }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var yearStepper: some View {
        HStack {
            Button { year -= 1 } label: { Image(systemName: "chevron.left").minimumHitTarget() }
                .disabled(year <= bounds.lowerBound)
                .accessibilityLabel("journal.monthPicker.prevYear")
            Spacer()
            Text(verbatim: String(year))
                .font(.appHeadline)
                .foregroundStyle(Color.forestText)
            Spacer()
            Button { year += 1 } label: { Image(systemName: "chevron.right").minimumHitTarget() }
                .disabled(year >= bounds.upperBound)
                .accessibilityLabel("journal.monthPicker.nextYear")
        }
        .foregroundStyle(Color.forestPrimary)
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(.appCaptionMedium)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .foregroundStyle(selected ? Color.forestOnPrimary : Color.forestText)
                .background(
                    selected ? AnyShapeStyle(Color.forestPrimary) : AnyShapeStyle(Color.forestSurfaceMuted),
                    in: Capsule()
                )
        }
        .buttonStyle(.plain)
    }

    private func monthName(_ item: Int) -> String {
        guard let date = calendar.date(from: DateComponents(year: year, month: item, day: 1)) else { return "" }
        return DateUtils.string(date, format: "LLL", locale: AppLocale.locale, calendar: calendar)
            .replacingOccurrences(of: ".", with: "")
            .capitalized(with: AppLocale.locale)
    }

    private func weekLabel(_ ref: WeekRef, index: Int) -> String {
        let short = WeekLabelFormatter(week: week, locale: AppLocale.locale).shortLabel(for: ref)
        if ref == week.currentWeek() {
            return String(localized: "journal.monthPicker.currentWeek \(short)")
        }
        return String(localized: "journal.monthPicker.weekN \(index + 1) \(short)")
    }

    @ViewBuilder private var spillNote: some View {
        let names = MonthWeekPicker.spillMonths(weeks, year: year, month: month, week: week).map {
            DateUtils.string($0, format: "LLLL", locale: AppLocale.locale, calendar: calendar)
        }
        if !names.isEmpty {
            Text("journal.calendar.weekSpills \(names.joined(separator: ", "))")
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
        }
    }
}
