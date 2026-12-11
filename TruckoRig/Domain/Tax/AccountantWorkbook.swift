import Foundation

/// One load row in the accountant workbook. `onDutyDays` is
/// `PerDiemCalculator.uniqueOnDutyDates` for that load inside the export year.
public struct AccountantWorkbookLoad: Equatable, Sendable {
    public var date: String
    public var tripId: String
    public var route: String
    public var rate: MoneyCents
    public var miles: Double
    public var onDutyDays: Int

    public init(
        date: String,
        tripId: String,
        route: String,
        rate: MoneyCents,
        miles: Double,
        onDutyDays: Int
    ) {
        self.date = date
        self.tripId = tripId
        self.route = route
        self.rate = rate
        self.miles = miles
        self.onDutyDays = onDutyDays
    }
}

/// One diesel row. Prices are dollars. `nil` is an empty cell; a real zero stays numeric, matching Android.
public struct AccountantWorkbookDiesel: Equatable, Sendable {
    public var weekNumber: Int
    public var year: Int
    public var weekStartDate: String
    public var weekEndDate: String
    public var totalAmount: MoneyCents
    public var gallons: Double?
    public var pricePerGallon: Double?
    public var discountPricePerGallon: Double?
    public var location: String

    public init(
        weekNumber: Int,
        year: Int,
        weekStartDate: String,
        weekEndDate: String,
        totalAmount: MoneyCents,
        gallons: Double?,
        pricePerGallon: Double?,
        discountPricePerGallon: Double?,
        location: String
    ) {
        self.weekNumber = weekNumber
        self.year = year
        self.weekStartDate = weekStartDate
        self.weekEndDate = weekEndDate
        self.totalAmount = totalAmount
        self.gallons = gallons
        self.pricePerGallon = pricePerGallon
        self.discountPricePerGallon = discountPricePerGallon
        self.location = location
    }
}

/// Every other-expense row is listed with its reimbursement status; only `none` is deductible.
public struct AccountantWorkbookExpense: Equatable, Sendable {
    public var date: String
    public var description: String
    public var amount: MoneyCents
    /// `none`, `pending` or `reimbursed`.
    public var status: String

    public init(date: String, description: String, amount: MoneyCents, status: String = "none") {
        self.date = date
        self.description = description
        self.amount = amount
        self.status = status
    }

    public var isDeductible: Bool { ReimbursementStatus(raw: status).isOutOfPocket }
}

public struct AccountantWorkbookMaintenance: Equatable, Sendable {
    public var serviceDate: String
    public var serviceName: String
    public var description: String
    public var amount: MoneyCents

    public init(serviceDate: String, serviceName: String, description: String, amount: MoneyCents) {
        self.serviceDate = serviceDate
        self.serviceName = serviceName
        self.description = description
        self.amount = amount
    }
}

/// Year-scoped rows for the accountant workbook. Field roles match Android
/// `AccountantWorkbookBuilder.Input`.
public struct AccountantWorkbookInput: Equatable, Sendable {
    public var year: Int
    public var loads: [AccountantWorkbookLoad]
    public var diesel: [AccountantWorkbookDiesel]
    public var perDiemDates: Set<String>
    public var maintenance: [AccountantWorkbookMaintenance]
    public var expenses: [AccountantWorkbookExpense]
    public var grossIncome: Double
    /// Paychecks of the year by tax date (Paychecks sheet; omitted when empty).
    public var paychecks: [AccountantWorkbookPaycheck]
    /// Per-diem days added by hand (Source "Manual"); the rest come from loads.
    public var manualPerDiemDates: Set<String>
    public var payments: [AccountantWorkbookPayment]
    /// Nil for company W-2 (no estimate).
    public var estimatedTaxCents: Int64?
    /// Pre-localized cash-basis note, or nil when no paycheck crossed the year boundary.
    public var reconciliationNote: String?

    public init(
        year: Int,
        loads: [AccountantWorkbookLoad],
        diesel: [AccountantWorkbookDiesel],
        perDiemDates: Set<String>,
        maintenance: [AccountantWorkbookMaintenance],
        expenses: [AccountantWorkbookExpense] = [],
        grossIncome: Double,
        paychecks: [AccountantWorkbookPaycheck] = [],
        manualPerDiemDates: Set<String> = [],
        payments: [AccountantWorkbookPayment] = [],
        estimatedTaxCents: Int64? = nil,
        reconciliationNote: String? = nil
    ) {
        self.paychecks = paychecks
        self.manualPerDiemDates = manualPerDiemDates
        self.payments = payments
        self.estimatedTaxCents = estimatedTaxCents
        self.reconciliationNote = reconciliationNote
        self.year = year
        self.loads = loads
        self.diesel = diesel
        self.perDiemDates = perDiemDates
        self.maintenance = maintenance
        self.expenses = expenses
        self.grossIncome = grossIncome
    }
}

/// Excel workbook with the same sheets, columns, headers, totals and file-name label as
/// Android `AccountantWorkbookBuilder`. The container is OOXML `.xlsx` rather than SpreadsheetML `.xls`.
/// Captions inside the accountant workbook, in the app language (Android B13 parity).
public enum AccountantWorkbookLanguage: Sendable, CaseIterable {
    case russian
    case english
    case french
    case spanish

    /// Workbook captions follow the app language: the forced app language first, then the device list.
    /// Languages the app doesn't ship fall back to English.
    public static func resolve(appLanguageTag: String?, preferredLanguages: [String]) -> AccountantWorkbookLanguage {
        let tag = (appLanguageTag ?? preferredLanguages.first ?? "en").lowercased()
        if tag.hasPrefix("ru") { return .russian }
        if tag.hasPrefix("fr") { return .french }
        if tag.hasPrefix("es") { return .spanish }
        return .english
    }
}

public struct AccountantWorkbookCopy: Equatable, Sendable {
    public var summaryTitle: String
    public var year: String
    public var grossIncome: String
    public var loadCount: String
    public var loadSum: String
    public var dieselCount: String
    public var dieselSum: String
    public var perDiemDays: String
    public var perDiemRate: String
    public var perDiemSum: String
    public var maintenanceCount: String
    public var maintenanceSum: String
    public var expenseCount: String
    public var expenseSum: String
    public var hintLabel: String
    public var hint: String
    public var summarySheet: String
    public var loadsSheet: String
    public var loadsHeader: [String]
    public var dieselSheet: String
    public var dieselHeader: [String]
    public var perDiemSheet: String
    public var perDiemHeader: [String]
    public var maintenanceSheet: String
    public var maintenanceHeader: [String]
    public var expensesSheet: String
    public var expensesHeader: [String]
    public var total: String
    public var perDiemDayOne: String
    public var perDiemDayOther: String
    /// Column captions used only when the workbook is shown in kilometers and liters.
    public var metricDistance: String
    public var metricRate: String
    public var metricVolume: String
    public var metricPrice: String
    public var metricDiscountPrice: String

    public func perDiemTotal(count: Int) -> String {
        let unit = count == 0 || count == 1 ? perDiemDayOne : perDiemDayOther
        return "\(total) (\(count) \(unit))"
    }

    public func loadsHeader(units: MeasurementSystem) -> [String] {
        guard units == .kilometers else { return loadsHeader }
        var header = loadsHeader
        if header.count > 5 {
            header[4] = metricDistance
            header[5] = metricRate
        }
        return header
    }

    public func dieselHeader(units: MeasurementSystem) -> [String] {
        guard units == .kilometers else { return dieselHeader }
        var header = dieselHeader
        if header.count > 7 {
            header[5] = metricVolume
            header[6] = metricPrice
            header[7] = metricDiscountPrice
        }
        return header
    }

    public static let russian = AccountantWorkbookCopy(
        summaryTitle: "TruckoRig — отчёт для бухгалтера",
        year: "Год",
        grossIncome: "Валовой доход (зарплата), USD",
        loadCount: "Грузов",
        loadSum: "Сумма ставок грузов, USD",
        dieselCount: "Заправок дизеля",
        dieselSum: "Дизель всего, USD",
        perDiemDays: "Дней на рейсах (суточные)",
        perDiemRate: "Ставка суточных, USD/день",
        perDiemSum: "Суточные всего, USD",
        maintenanceCount: "Записей ТО",
        maintenanceSum: "ТО всего, USD",
        expenseCount: "Прочих расходов",
        expenseSum: "Прочие расходы всего, USD",
        hintLabel: "Подсказка",
        hint: "Каждый лист — отдельная таблица. Откройте в Excel / Google Таблицах. Отправьте через Telegram, WhatsApp или почту.",
        summarySheet: "Сводка",
        loadsSheet: "Грузы",
        loadsHeader: ["Дата", "Trip ID", "Маршрут", "Ставка, USD", "Мили", "RPM", "Дней на рейсе"],
        dieselSheet: "Дизель",
        dieselHeader: [
            "Неделя", "Год", "Начало недели", "Конец недели", "Сумма, USD",
            "Галлоны", "Цена / гал", "Цена со скидкой / гал", "Экономия, USD", "Место",
        ],
        perDiemSheet: "Суточные",
        perDiemHeader: ["Дата на рейсе", "Ставка, USD", "Сумма, USD"],
        maintenanceSheet: "ТО",
        maintenanceHeader: ["Дата ТО", "Услуга", "Описание", "Сумма, USD"],
        expensesSheet: "Прочие",
        expensesHeader: ["Дата", "Описание", "Сумма, USD", "Статус"],
        total: "ИТОГО",
        perDiemDayOne: "дн.",
        perDiemDayOther: "дн.",
        metricDistance: "Километры",
        metricRate: "$/км",
        metricVolume: "Литры",
        metricPrice: "Цена / л",
        metricDiscountPrice: "Цена со скидкой / л"
    )

    public static let french = AccountantWorkbookCopy(
        summaryTitle: "TruckoRig — rapport pour le comptable",
        year: "Année",
        grossIncome: "Revenu brut (paie), USD",
        loadCount: "Voyages",
        loadSum: "Somme des taux, USD",
        dieselCount: "Pleins de diesel",
        dieselSum: "Diesel total, USD",
        perDiemDays: "Jours en voyage (indemnité)",
        perDiemRate: "Taux de l'indemnité, USD/jour",
        perDiemSum: "Indemnité totale, USD",
        maintenanceCount: "Entrées d'entretien",
        maintenanceSum: "Entretien total, USD",
        expenseCount: "Autres dépenses",
        expenseSum: "Autres dépenses au total, USD",
        hintLabel: "Note",
        hint: "Chaque feuille est un tableau distinct. Ouvrez-le dans Excel ou Google Sheets. Envoyez-le par Telegram, WhatsApp ou courriel.",
        summarySheet: "Sommaire",
        loadsSheet: "Voyages",
        loadsHeader: ["Date", "Trip ID", "Trajet", "Taux, USD", "Miles", "RPM", "Jours en voyage"],
        dieselSheet: "Diesel",
        dieselHeader: [
            "Semaine", "Année", "Début de la semaine", "Fin de la semaine", "Montant, USD",
            "Gallons", "Prix / gal", "Prix avec rabais / gal", "Économie, USD", "Lieu",
        ],
        perDiemSheet: "Indemnité",
        perDiemHeader: ["Date en voyage", "Taux, USD", "Montant, USD"],
        maintenanceSheet: "Entretien",
        maintenanceHeader: ["Date d'entretien", "Service", "Description", "Montant, USD"],
        expensesSheet: "Autres",
        expensesHeader: ["Date", "Description", "Montant, USD", "Statut"],
        total: "TOTAL",
        perDiemDayOne: "jour",
        perDiemDayOther: "jours",
        metricDistance: "Kilomètres",
        metricRate: "$/km",
        metricVolume: "Litres",
        metricPrice: "Prix / L",
        metricDiscountPrice: "Prix avec rabais / L"
    )

    public static let english = AccountantWorkbookCopy(
        summaryTitle: "TruckoRig — report for the accountant",
        year: "Year",
        grossIncome: "Gross income (paychecks), USD",
        loadCount: "Loads",
        loadSum: "Load rates total, USD",
        dieselCount: "Diesel fills",
        dieselSum: "Diesel total, USD",
        perDiemDays: "Days on the road (per diem)",
        perDiemRate: "Per diem rate, USD/day",
        perDiemSum: "Per diem total, USD",
        maintenanceCount: "Maintenance records",
        maintenanceSum: "Maintenance total, USD",
        expenseCount: "Other expenses",
        expenseSum: "Other expenses total, USD",
        hintLabel: "Note",
        hint: "Each sheet is a separate table. Open it in Excel or Google Sheets. "
            + "Send it by Telegram, WhatsApp or email.",
        summarySheet: "Summary",
        loadsSheet: "Loads",
        loadsHeader: ["Date", "Trip ID", "Route", "Rate, USD", "Miles", "RPM", "Days on trip"],
        dieselSheet: "Diesel",
        dieselHeader: [
            "Week", "Year", "Week start", "Week end", "Amount, USD",
            "Gallons", "Price / gal", "Discounted price / gal", "Savings, USD", "Location",
        ],
        perDiemSheet: "Per diem",
        perDiemHeader: ["Day on the road", "Rate, USD", "Amount, USD"],
        maintenanceSheet: "Maintenance",
        maintenanceHeader: ["Service date", "Service", "Description", "Amount, USD"],
        expensesSheet: "Other",
        expensesHeader: ["Date", "Description", "Amount, USD", "Status"],
        total: "TOTAL",
        perDiemDayOne: "day",
        perDiemDayOther: "days",
        metricDistance: "Kilometers",
        metricRate: "$/km",
        metricVolume: "Liters",
        metricPrice: "Price / L",
        metricDiscountPrice: "Discounted price / L"
    )

    public static let spanish = AccountantWorkbookCopy(
        summaryTitle: "TruckoRig — informe para el contador",
        year: "Año",
        grossIncome: "Ingreso bruto (pagos), USD",
        loadCount: "Cargas",
        loadSum: "Suma de tarifas, USD",
        dieselCount: "Cargas de diésel",
        dieselSum: "Diésel total, USD",
        perDiemDays: "Días en ruta (viáticos)",
        perDiemRate: "Tarifa de viáticos, USD/día",
        perDiemSum: "Viáticos totales, USD",
        maintenanceCount: "Registros de mantenimiento",
        maintenanceSum: "Mantenimiento total, USD",
        expenseCount: "Otros gastos",
        expenseSum: "Otros gastos en total, USD",
        hintLabel: "Nota",
        hint: "Cada hoja es una tabla aparte. Ábrala en Excel o Google Sheets. "
            + "Envíela por Telegram, WhatsApp o correo.",
        summarySheet: "Resumen",
        loadsSheet: "Cargas",
        loadsHeader: ["Fecha", "Trip ID", "Ruta", "Tarifa, USD", "Millas", "RPM", "Días en ruta"],
        dieselSheet: "Diésel",
        dieselHeader: [
            "Semana", "Año", "Inicio de semana", "Fin de semana", "Monto, USD",
            "Galones", "Precio / gal", "Precio con descuento / gal", "Ahorro, USD", "Lugar",
        ],
        perDiemSheet: "Viáticos",
        perDiemHeader: ["Día en ruta", "Tarifa, USD", "Monto, USD"],
        maintenanceSheet: "Mantenimiento",
        maintenanceHeader: ["Fecha de servicio", "Servicio", "Descripción", "Monto, USD"],
        expensesSheet: "Otros",
        expensesHeader: ["Fecha", "Descripción", "Monto, USD", "Estado"],
        total: "TOTAL",
        perDiemDayOne: "día",
        perDiemDayOther: "días",
        metricDistance: "Kilómetros",
        metricRate: "$/km",
        metricVolume: "Litros",
        metricPrice: "Precio / L",
        metricDiscountPrice: "Precio con descuento / L"
    )

    public static func resolve(_ language: AccountantWorkbookLanguage) -> AccountantWorkbookCopy {
        switch language {
        case .russian: return .russian
        case .english: return .english
        case .french: return .french
        case .spanish: return .spanish
        }
    }
}

public enum AccountantWorkbook {
    public static let displayName = "TruckoRig"
    public static let filePrefix = "TruckoRig"

    public static func resolveSections(_ sections: Set<AccountantExportSection>) -> Set<AccountantExportSection> {
        AccountantExportSection.resolve(sections)
    }

    public static func fileLabel(_ sections: Set<AccountantExportSection>) -> String {
        let resolved = resolveSections(sections)
        if resolved == AccountantExportSection.resolve([.all]) { return "All" }
        if resolved.count == 1, let only = resolved.first {
            switch only {
            case .loads: return "Loads"
            case .diesel: return "Diesel"
            case .perDiem: return "PerDiem"
            case .maintenance: return "Maintenance"
            case .expenses: return "Expenses"
            case .all: return "All"
            }
        }
        return "Custom"
    }

    /// `TruckoRig_Tax_{year}_{label}_{yyyyMMdd}.xlsx`. Android uses the same stem with `.xls`.
    public static func fileName(
        year: Int,
        sections: Set<AccountantExportSection>,
        day: Date = Date(),
        calendar: Calendar = .current
    ) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: day)
        let stamp = String(format: "%04d%02d%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        return "\(filePrefix)_Tax_\(year)_\(fileLabel(sections))_\(stamp).xlsx"
    }

    public static func isEmpty(_ input: AccountantWorkbookInput, sections: Set<AccountantExportSection>) -> Bool {
        let resolved = resolveSections(sections)
        return resolved.allSatisfy { section in
            switch section {
            case .loads: return input.loads.isEmpty
            case .diesel: return input.diesel.isEmpty
            case .perDiem: return input.perDiemDates.isEmpty
            case .maintenance: return input.maintenance.isEmpty
            case .expenses: return input.expenses.isEmpty
            case .all:
                return input.loads.isEmpty
                    && input.diesel.isEmpty
                    && input.perDiemDates.isEmpty
                    && input.maintenance.isEmpty
                    && input.expenses.isEmpty
            }
        }
    }

    public static func sheets(
        input: AccountantWorkbookInput,
        sections requested: Set<AccountantExportSection>,
        language: AccountantWorkbookLanguage = .russian,
        units: MeasurementSystem = .miles
    ) -> [XlsxSheet] {
        let sections = resolveSections(requested)
        let copy = AccountantWorkbookCopy.resolve(language)
        let tax = AccountantWorkbookTaxCopy.resolve(language)
        var sheets = [summarySheet(input, sections: sections, copy: copy, tax: tax)]
        if sections.contains(.loads) {
            sheets.append(loadsSheet(input, copy: copy, units: units))
        }
        if sections.contains(.diesel) {
            sheets.append(dieselSheet(input, copy: copy, units: units))
        }
        if sections.contains(.perDiem) {
            sheets.append(perDiemSheet(input, copy: copy, tax: tax))
        }
        if sections.contains(.maintenance) {
            sheets.append(maintenanceSheet(input, copy: copy))
        }
        if sections.contains(.expenses) {
            sheets.append(expensesSheet(input, copy: copy))
        }
        if !input.paychecks.isEmpty {
            sheets.append(AccountantWorkbookTaxSheets.paychecksSheet(input, copy: copy, tax: tax))
        }
        return sheets
    }

    public static func data(
        input: AccountantWorkbookInput,
        sections: Set<AccountantExportSection>,
        language: AccountantWorkbookLanguage = .russian,
        units: MeasurementSystem = .miles
    ) -> Data {
        XlsxWorkbook.data(sheets: sheets(input: input, sections: sections, language: language, units: units))
    }

    /// Dollars saved versus list price, in cents, using Android `UnitPrice.timesGallons` rounding.
    /// `nil` (empty cell) when gallons or either price is missing or not positive.
    /// Zero when both prices are positive and the discount is not lower.
    public static func savingsCents(
        gallons: Double?,
        pricePerGallon: Double?,
        discountPricePerGallon: Double?
    ) -> MoneyCents? {
        guard let gallons, gallons > 0,
              let pricePerGallon, pricePerGallon > 0,
              let discountPricePerGallon, discountPricePerGallon > 0
        else { return nil }
        let gap = UnitPricePlain.thousandths(from: pricePerGallon) - UnitPricePlain.thousandths(from: discountPricePerGallon)
        if gap <= 0 { return .zero }
        return UnitPricePlain.timesGallons(thousandths: gap, gallons: gallons)
    }

    private static func summarySheet(
        _ input: AccountantWorkbookInput,
        sections: Set<AccountantExportSection>,
        copy: AccountantWorkbookCopy,
        tax: AccountantWorkbookTaxCopy
    ) -> XlsxSheet {
        let loadsTotal = input.loads.reduce(MoneyCents.zero) { $0 + $1.rate }
        let dieselTotal = input.diesel.reduce(MoneyCents.zero) { $0 + $1.totalAmount }
        let perDiemDays = input.perDiemDates.count
        let perDiemTotals = PerDiemCalculator.totals(input.perDiemDates)
        let maintenanceTotal = input.maintenance.reduce(MoneyCents.zero) { $0 + $1.amount }
        var rows: [[XlsxCell]] = [
            [.text(copy.summaryTitle), .blank],
            [.text(copy.year), integer(input.year)],
            [.text(copy.grossIncome), money(input.grossIncome)],
            [.blank, .blank],
        ]
        if sections.contains(.loads) {
            rows.append([.text(copy.loadCount), integer(input.loads.count)])
            rows.append([.text(copy.loadSum), money(loadsTotal)])
        }
        if sections.contains(.diesel) {
            rows.append([.text(copy.dieselCount), integer(input.diesel.count)])
            rows.append([.text(copy.dieselSum), money(dieselTotal)])
        }
        if sections.contains(.perDiem) {
            rows.append([.text(copy.perDiemDays), integer(perDiemDays)])
            rows.append([.text(copy.perDiemRate), perDiemRateCell(input.perDiemDates)])
            rows.append([.text(tax.perDiemFull), money(MoneyCents(cents: perDiemTotals.fullCents))])
            rows.append([.text(tax.perDiemDeductible), money(MoneyCents(cents: perDiemTotals.deductibleCents))])
        }
        if sections.contains(.maintenance) {
            rows.append([.text(copy.maintenanceCount), integer(input.maintenance.count)])
            rows.append([.text(copy.maintenanceSum), money(maintenanceTotal)])
        }
        if sections.contains(.expenses) {
            let deductible = input.expenses.filter(\.isDeductible)
            let expenseTotal = deductible.reduce(MoneyCents.zero) { $0 + $1.amount }
            rows.append([.text(copy.expenseCount), integer(deductible.count)])
            rows.append([.text(copy.expenseSum), money(expenseTotal)])
        }
        rows += AccountantWorkbookTaxSheets.summaryRows(input, tax: tax)
        rows.append([.blank, .blank])
        rows.append([
            .text(copy.hintLabel),
            .text(copy.hint),
        ])
        return XlsxSheet(name: copy.summarySheet, rows: rows, headerRow: false)
    }

    private static func loadsSheet(
        _ input: AccountantWorkbookInput,
        copy: AccountantWorkbookCopy,
        units: MeasurementSystem
    ) -> XlsxSheet {
        let header = copy.loadsHeader(units: units).map {
            XlsxCell.text($0)
        }
        let body = input.loads.sorted { $0.date < $1.date }.map { load -> [XlsxCell] in
            let rpm = load.miles > 0 ? load.rate.dollars / load.miles : 0
            let shownRate = units == .kilometers ? MeasurementUnits.perKilometer(fromPerMile: rpm) : rpm
            return [
                isoDate(load.date),
                .text(load.tripId),
                .text(load.route),
                money(load.rate),
                distanceCell(load.miles, units: units),
                rpmCell(shownRate),
                integer(load.onDutyDays),
            ]
        }
        return XlsxSheet(name: copy.loadsSheet, rows: [header] + body, headerRow: true)
    }

    private static func dieselSheet(
        _ input: AccountantWorkbookInput,
        copy: AccountantWorkbookCopy,
        units: MeasurementSystem
    ) -> XlsxSheet {
        let header = copy.dieselHeader(units: units).map { XlsxCell.text($0) }
        let body = input.diesel.sorted {
            ($0.year, $0.weekNumber) < ($1.year, $1.weekNumber)
        }.map { fill -> [XlsxCell] in
            let savings = savingsCents(
                gallons: fill.gallons,
                pricePerGallon: fill.pricePerGallon,
                discountPricePerGallon: fill.discountPricePerGallon
            )
            return [
                integer(fill.weekNumber),
                integer(fill.year),
                isoDate(fill.weekStartDate),
                isoDate(fill.weekEndDate),
                money(fill.totalAmount),
                volumeCell(fill.gallons, units: units),
                unitPriceCell(fill.pricePerGallon, units: units),
                unitPriceCell(fill.discountPricePerGallon, units: units),
                moneyOrBlank(savings),
                .text(fill.location),
            ]
        }
        return XlsxSheet(name: copy.dieselSheet, rows: [header] + body, headerRow: true)
    }

    /// Android layout: date, source (load / manual), rate of that day, deductible 80% of it.
    private static func perDiemSheet(
        _ input: AccountantWorkbookInput,
        copy: AccountantWorkbookCopy,
        tax: AccountantWorkbookTaxCopy
    ) -> XlsxSheet {
        let columns = [
            copy.perDiemHeader.first ?? "",
            tax.source,
            copy.perDiemHeader.dropFirst().first ?? "",
            tax.perDiemDeductibleColumn,
        ]
        let header = columns.map { XlsxCell.text($0) }
        // Rate per date: $69 before Oct 1 2024, $80 from then (TaxEngine.perDiemRateCents).
        let body = input.perDiemDates.sorted().map { day -> [XlsxCell] in
            [
                isoDate(day),
                .text(input.manualPerDiemDates.contains(day) ? tax.sourceManual : tax.sourceLoad),
                money(MoneyCents(cents: PerDiemCalculator.rateCents(day))),
                money(MoneyCents(cents: PerDiemCalculator.deductibleCents(day))),
            ]
        }
        let total = [
            XlsxCell.text(copy.perDiemTotal(count: input.perDiemDates.count)),
            .blank,
            perDiemRateCell(input.perDiemDates),
            money(MoneyCents(cents: PerDiemCalculator.totals(input.perDiemDates).deductibleCents)),
        ]
        return XlsxSheet(name: copy.perDiemSheet, rows: [header] + body + [total], headerRow: true)
    }

    /// One rate when every date shares it, otherwise "69.00 / 80.00" (2024 crosses the Oct 1 change).
    private static func perDiemRateCell(_ dates: Set<String>) -> XlsxCell {
        let rates = Set(dates.map(PerDiemCalculator.rateCents)).sorted()
        if rates.isEmpty {
            return money(MoneyCents(cents: PerDiemCalculator.rateCents(FinanceDate.of(date: Date()).iso)))
        }
        if rates.count == 1 { return money(MoneyCents(cents: rates[0])) }
        return .text(rates.map { MoneyCents(cents: $0).formatPlain() }.joined(separator: " / "))
    }

    private static func maintenanceSheet(_ input: AccountantWorkbookInput, copy: AccountantWorkbookCopy) -> XlsxSheet {
        let header = copy.maintenanceHeader.map { XlsxCell.text($0) }
        let body = input.maintenance.map { entry -> [XlsxCell] in
            [isoDate(entry.serviceDate), .text(entry.serviceName), .text(entry.description), money(entry.amount)]
        }
        let total = input.maintenance.reduce(MoneyCents.zero) { $0 + $1.amount }
        return XlsxSheet(
            name: copy.maintenanceSheet,
            rows: [header] + body + [[.text(copy.total), .blank, .blank, money(total)]],
            headerRow: true
        )
    }

    private static func expensesSheet(_ input: AccountantWorkbookInput, copy: AccountantWorkbookCopy) -> XlsxSheet {
        let header = copy.expensesHeader.map { XlsxCell.text($0) }
        let body = input.expenses.sorted { $0.date < $1.date }.map { expense -> [XlsxCell] in
            [isoDate(expense.date), .text(expense.description), money(expense.amount), .text(expense.status)]
        }
        // Totals count only deductible (status `none`) rows; pending/reimbursed are listed, not summed.
        let total = input.expenses.filter(\.isDeductible).reduce(MoneyCents.zero) { $0 + $1.amount }
        return XlsxSheet(
            name: copy.expensesSheet,
            rows: [header] + body + [[.text(copy.total), .blank, money(total), .blank]],
            headerRow: true
        )
    }

    private static func isoDate(_ iso: String) -> XlsxCell {
        XlsxCell.date(iso: iso)
    }

    private static func money(_ cents: MoneyCents) -> XlsxCell {
        .number(raw: cents.formatPlain(), format: .money)
    }

    private static func money(_ dollars: Double) -> XlsxCell {
        .number(raw: plain(dollars), format: .money)
    }

    private static func moneyOrBlank(_ cents: MoneyCents?) -> XlsxCell {
        guard let cents else { return .blank }
        return money(cents)
    }

    private static func integer(_ value: Int) -> XlsxCell {
        .number(raw: String(value), format: .integer)
    }

    /// Miles stay an integer. Kilometers use two decimals and stay a number, not text.
    private static func distanceCell(_ miles: Double, units: MeasurementSystem) -> XlsxCell {
        if units == .kilometers {
            return .number(raw: plain(MeasurementUnits.kilometers(fromMiles: miles), digits: 2), format: .decimal2)
        }
        return .number(raw: plain(miles, digits: 0), format: .integer)
    }

    private static func rpmCell(_ value: Double) -> XlsxCell {
        .number(raw: plain(value), format: .decimal2)
    }

    private static func volumeCell(_ gallons: Double?, units: MeasurementSystem) -> XlsxCell {
        guard let gallons else { return .blank }
        let shown = units == .kilometers ? MeasurementUnits.liters(fromGallons: gallons) : gallons
        return .number(raw: plain(shown), format: .decimal2)
    }

    private static func unitPriceCell(_ dollars: Double?, units: MeasurementSystem) -> XlsxCell {
        let shown: Double?
        if let dollars, units == .kilometers {
            shown = MeasurementUnits.pricePerLiter(fromPricePerGallon: dollars)
        } else {
            shown = dollars
        }
        let raw = unitPrice(shown)
        guard !raw.isEmpty else { return .blank }
        return .number(raw: raw, format: .decimal3)
    }

    /// `nil` and non-finite prices are an empty cell. Zero is the numeric value `0.000`.
    private static func unitPrice(_ dollars: Double?) -> String {
        guard let dollars, dollars.isFinite else { return "" }
        return UnitPricePlain.formatPlain(thousandths: UnitPricePlain.thousandths(from: dollars))
    }

    private static func plain(_ value: Double, digits: Int = 2) -> String {
        String(format: "%.\(digits)f", locale: Locale(identifier: "en_US_POSIX"), arguments: [value])
    }
}

/// Three-decimal per-gallon price, matching Android `UnitPrice`.
enum UnitPricePlain {
    static func thousandths(from value: Double) -> Int64 {
        guard value.isFinite else { return 0 }
        let sign: Int64 = value < 0 ? -1 : 1
        let scaled = abs(value) * 1000
        return sign * Int64((scaled + 1e-8).rounded(.toNearestOrAwayFromZero))
    }

    static func formatPlain(thousandths: Int64) -> String {
        let negative = thousandths < 0
        let absolute = abs(thousandths)
        let dollars = absolute / 1000
        let fraction = String(format: "%03d", absolute % 1000)
        return "\(negative ? "-" : "")\(dollars).\(fraction)"
    }

    /// Gallons times a per-gallon price in thousandths, half-up to cents.
    static func timesGallons(thousandths: Int64, gallons: Double) -> MoneyCents {
        if gallons <= 0 || thousandths == 0 { return .zero }
        let gallonHundredths = Int64((gallons * 100).rounded(.toNearestOrAwayFromZero))
        if gallonHundredths <= 0 { return .zero }
        let negative = thousandths < 0
        let product = abs(thousandths) * gallonHundredths
        let cents = (product + 500) / 1000
        return MoneyCents(cents: negative ? -cents : cents)
    }
}
