import SwiftUI

/// Journal "Load calendar": month grid with a dot on days that have a load (Android
/// `HomeCalendarDialog` + `LoadCalendarWithDots`). A day opens that day; "Select week" opens
/// the reporting week of the selected day (or of the 1st of the shown month).
struct LoadCalendarSheet: View {

    let loads: [Load]
    let week: TruckingWeek
    let selectedDay: Date?
    var onSelectDay: (Date) -> Void
    var onSelectWeek: (Date) -> Void
    var onSelectRange: ((Date, Date) -> Void)?
    var rangeStart: Date = Date()
    var rangeEnd: Date = Date()

    @Environment(\.dismiss) private var dismiss
    private enum Mode: Hashable { case day, week, range }
    @State private var mode: Mode = .day
    @State private var from: Date
    @State private var to: Date
    @State private var year: Int
    @State private var month: Int

    init(
        loads: [Load],
        week: TruckingWeek,
        selectedDay: Date?,
        onSelectDay: @escaping (Date) -> Void,
        onSelectWeek: @escaping (Date) -> Void,
        onSelectRange: ((Date, Date) -> Void)? = nil,
        initialMode: String = "day",
        rangeStart: Date = Date(),
        rangeEnd: Date = Date()
    ) {
        self.loads = loads
        self.week = week
        self.selectedDay = selectedDay
        self.onSelectDay = onSelectDay
        self.onSelectWeek = onSelectWeek
        self.onSelectRange = onSelectRange
        self.rangeStart = rangeStart
        self.rangeEnd = rangeEnd
        _from = State(initialValue: rangeStart)
        _to = State(initialValue: rangeEnd)
        _mode = State(initialValue: initialMode == "range" ? .range : (initialMode == "week" ? .week : .day))
        let anchor = week.calendar.dateComponents([.year, .month], from: selectedDay ?? Date())
        _year = State(initialValue: anchor.year ?? 2026)
        _month = State(initialValue: anchor.month ?? 1)
    }

    private var calendar: Calendar { week.calendar }

    private var grid: LoadCalendarMonth? {
        LoadCalendarMonth(year: year, month: month, calendar: calendar)
    }

    private var daysWithLoads: Set<Date> {
        LoadCalendarMonth.daysWithLoads(loads.map { ($0.date, $0.effectiveFinishDate) }, calendar: calendar)
    }

    private var selectedStart: Date? {
        selectedDay.map { calendar.startOfDay(for: $0) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Spacing.standard) {
                    if onSelectRange != nil {
                        CabinPillPicker(
                            selection: $mode,
                            options: [
                                CabinPillOption(Mode.day, title: "journal.calendar.mode.day"),
                                CabinPillOption(Mode.week, title: "journal.calendar.mode.week"),
                                CabinPillOption(Mode.range, title: "journal.calendar.mode.range"),
                            ],
                            accessibilityName: "journal.calendar.title"
                        )
                        .accessibilityIdentifier("qa.calendar.mode")
                    }
                    if mode == .range {
                        rangePicker
                    } else {
                    monthHeader
                    weekdayHeader
                    if let grid {
                        let marked = daysWithLoads
                        ForEach(Array(grid.weeks.enumerated()), id: \.offset) { _, row in
                            HStack(spacing: 4) {
                                ForEach(row, id: \.date) { cell in
                                    dayCell(cell, hasLoad: marked.contains(cell.date))
                                }
                            }
                        }
                        spillNote(grid)
                    }
                    }
                    HStack(spacing: Spacing.standard) {
                      if mode == .range {
                        SoftButton(title: "journal.calendar.apply") {
                            onSelectRange?(min(from, to), max(from, to))
                            dismiss()
                        }
                        .accessibilityIdentifier("qa.calendar.applyRange")
                      } else if mode == .week && onSelectRange != nil {
                        Button("journal.calendar.selectWeek") {
                            onSelectWeek(selectedDay ?? firstOfMonth ?? Date())
                            dismiss()
                        }
                        .font(.appBodyMedium)
                        .foregroundStyle(Color.forestText)
                        .frame(maxWidth: .infinity)
                        .accessibilityIdentifier("qa.calendar.week")
                      } else if onSelectRange == nil {
                        Button("journal.calendar.selectWeek") {
                            onSelectWeek(selectedDay ?? firstOfMonth ?? Date())
                            dismiss()
                        }
                        .font(.appBodyMedium)
                        .foregroundStyle(Color.forestText)
                        .frame(maxWidth: .infinity)
                        .accessibilityIdentifier("qa.calendar.week")
                      } else {
                        Text("journal.calendar.pickDay")
                            .font(.appCaption)
                            .foregroundStyle(Color.forestTextSecondary)
                            .frame(maxWidth: .infinity)
                      }
                        SoftButton(title: "journal.calendar.close") { dismiss() }
                    }
                    .padding(.top, 8)
                }
                .padding(Spacing.section)
                .padReadable(maxWidth: 520)
            }
            .forestBackground()
            .navigationTitle("journal.calendar.title")
            .navigationBarTitleDisplayMode(.inline)
            // Always reachable, even when the bottom Close button is below the fold of the sheet.
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("journal.calendar.close") { dismiss() }
                        .accessibilityIdentifier("qa.calendar.close")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var rangePicker: some View {
        VStack(spacing: Spacing.tight) {
            DatePicker("journal.filter.from", selection: $from, displayedComponents: .date)
            DatePicker("journal.filter.to", selection: $to, in: from..., displayedComponents: .date)
        }
        .font(.appBody)
    }

    private var monthHeader: some View {
        HStack {
            Button { shift(-1) } label: {
                Image(systemName: "chevron.left").minimumHitTarget()
            }
            .accessibilityLabel("journal.calendar.prevMonth")
            Spacer()
            Text(monthTitle)
                .font(.appHeadline)
                .foregroundStyle(Color.forestText)
            Spacer()
            Button { shift(1) } label: {
                Image(systemName: "chevron.right").minimumHitTarget()
            }
            .accessibilityLabel("journal.calendar.nextMonth")
        }
        .foregroundStyle(Color.forestPrimary)
    }

    private var firstOfMonth: Date? {
        calendar.date(from: DateComponents(year: year, month: month, day: 1))
    }

    private var monthTitle: String {
        guard let first = firstOfMonth else { return "" }
        let title = DateUtils.string(first, format: "LLLL yyyy", locale: AppLocale.locale, calendar: calendar)
        return title.capitalized(with: AppLocale.locale)
    }

    private var weekdayHeader: some View {
        HStack(spacing: 4) {
            ForEach(0..<7, id: \.self) { offset in
                Text(weekdaySymbol(offset))
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private func weekdaySymbol(_ offset: Int) -> String {
        var localized = Calendar(identifier: .gregorian)
        localized.locale = AppLocale.locale
        let symbols = localized.shortStandaloneWeekdaySymbols
        let index = (calendar.firstWeekday - 1 + offset) % 7
        return symbols.indices.contains(index) ? symbols[index] : ""
    }

    private func dayCell(_ cell: LoadCalendarMonth.Cell, hasLoad: Bool) -> some View {
        let selected = cell.date == selectedStart
        let marked = hasLoad && cell.inMonth
        return Button {
            if mode == .week && onSelectRange != nil {
                onSelectWeek(cell.date)
            } else {
                onSelectDay(cell.date)
            }
            dismiss()
        } label: {
            VStack(spacing: 2) {
                Text(verbatim: "\(cell.day)")
                    .font(.appBody)
                    .monospacedDigit()
                    .foregroundStyle(
                        !cell.inMonth ? Color.forestTextSecondary.opacity(0.5)
                            : selected ? Color.forestPrimary : Color.forestText
                    )
                Circle()
                    .fill(marked ? Color.forestPrimary : Color.clear)
                    .frame(width: 6, height: 6)
            }
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(cellFill(selected: selected, marked: marked))
            )
        }
        .buttonStyle(.plain)
        .disabled(!cell.inMonth)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func cellFill(selected: Bool, marked: Bool) -> Color {
        if selected { return Color.forestPrimary.opacity(0.3) }
        return marked ? Color.forestPrimary.opacity(0.15) : Color.clear
    }

    @ViewBuilder
    private func spillNote(_ grid: LoadCalendarMonth) -> some View {
        let names = grid.spillMonths(calendar: calendar).map {
            DateUtils.string($0, format: "LLLL", locale: AppLocale.locale, calendar: calendar)
        }
        if !names.isEmpty {
            Text("journal.calendar.weekSpills \(names.joined(separator: ", "))")
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func shift(_ delta: Int) {
        let next = LoadCalendarMonth.shifted(year: year, month: month, by: delta)
        year = next.year
        month = next.month
    }
}
