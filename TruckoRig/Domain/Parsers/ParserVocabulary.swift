import Foundation

/// Label vocabulary shared by the chat parser: English plus the short slang dispatchers use in Russian, Spanish and
/// Uzbek. Same lists as Android `LoadSynonyms`; matching is case-insensitive.
enum LoadSynonyms {
    static let pickup = [
        "pu", "p/u", "pick ?ups?", "picks?", "origin", "loading",
        "загрузка", "пикап", "берем", "берём", "carga", "recoge", "sale de", "yuklash", "olish",
        "oladi",
    ]
    static let delivery = [
        "del", "drops?", "deliver(?:y|ies)", "destination", "stop\\s*[2-9]",
        "выгрузка", "деливери", "сдаем", "сдаём", "descarga", "entrega", "llega", "tushirish",
        "yetkazish", "topshiradi",
    ]
    static let rate = [
        "rate", "total", "payout", "all[\\s-]?in", "price", "рейт", "ставка", "платят", "баксов",
        "pago", "tarifa", "todo incluido", "narxi", "narx", "stavka", "jami",
    ]
    static let deadline = ["до", "before", "antes de(?: las)?", "gacha"]
    static let penalty = [
        "штраф", "multa", "descuento", "shtraf", "jarima", "fine[ds]?", "penalty", "lumper", "лампар", "лампер",
    ]
    static let deadhead = ["deadhead", "empty", "пустой", "vac[ií]o", "bo'sh"]
}

/// Letters a city name may use in the regex classes: ASCII plus Latin-1 and Latin Extended accents, so
/// `Montréal` and `San José` read whole. Cyrillic stays out, so a Russian label is never glued to a city.
enum CityLetters {
    /// Any case.
    static let lo = "A-Za-z\\u00C0-\\u024F"
    /// Capital first letter.
    static let up = "A-Z\\u00C0-\\u00DE"
    /// One word of a place, any case first letter: `[letter][letter.'-]*`.
    static let anyWord = "[\(lo)][\(lo).'\\-]*"
    /// One capitalised word, at least two letters: `[Capital][letter.'-]+`.
    static let capWord = "[\(up)][\(lo).'\\-]+"
    /// One capitalised word, one letter or more: `[Capital][letter.'-]*`.
    static let capWordOpt = "[\(up)][\(lo).'\\-]*"
}

/// US states, DC, all Canadian provinces and territories, and the Mexican state codes that cannot be
/// mistaken for a US state or a common word, plus full US state names for "SAYREVILLE,New Jersey 08872".
enum StateCodes {
    static let all: Set<String> = Set((
        "AL AK AZ AR CA CO CT DE DC FL GA HI ID IL IN IA KS KY LA ME MD MA MI MN MS MO MT " +
            "NE NV NH NJ NM NY NC ND OH OK OR PA RI SC SD TN TX UT VT VA WA WV WI WY " +
            "ON QC BC AB MB NS NB SK NL PE NT NU YT"
    ).split(separator: " ").map(String.init)).union(mexican)

    /// Mexico City (DF/CDMX) and states whose two-letter codes clash with no US state or parser word.
    /// `NL` (Nuevo León) is already in the list as Newfoundland and Labrador.
    static let mexican: Set<String> = ["DF", "QR", "JA", "GT", "QT", "SL", "AG", "YU"]

    static let byName: [String: String] = {
        let pairs = (
            "ALABAMA AL|ALASKA AK|ARIZONA AZ|ARKANSAS AR|CALIFORNIA CA|COLORADO CO|CONNECTICUT CT|" +
                "DELAWARE DE|FLORIDA FL|GEORGIA GA|HAWAII HI|IDAHO ID|ILLINOIS IL|INDIANA IN|IOWA IA|" +
                "KANSAS KS|KENTUCKY KY|LOUISIANA LA|MAINE ME|MARYLAND MD|MASSACHUSETTS MA|MICHIGAN MI|" +
                "MINNESOTA MN|MISSISSIPPI MS|MISSOURI MO|MONTANA MT|NEBRASKA NE|NEVADA NV|" +
                "NEW HAMPSHIRE NH|NEW JERSEY NJ|NEW MEXICO NM|NEW YORK NY|NORTH CAROLINA NC|" +
                "NORTH DAKOTA ND|OHIO OH|OKLAHOMA OK|OREGON OR|PENNSYLVANIA PA|RHODE ISLAND RI|" +
                "SOUTH CAROLINA SC|SOUTH DAKOTA SD|TENNESSEE TN|TEXAS TX|UTAH UT|VERMONT VT|" +
                "VIRGINIA VA|WASHINGTON WA|WEST VIRGINIA WV|WISCONSIN WI|WYOMING WY"
        ).split(separator: "|")
        var map: [String: String] = [:]
        for pair in pairs {
            guard let space = pair.lastIndex(of: " ") else { continue }
            map[String(pair[..<space])] = String(pair[pair.index(after: space)...])
        }
        return map
    }()
}

/// Calendar day helpers for the text parsers: dates are whole days in the given time zone.
struct ParserDay: Equatable, Comparable, Sendable {
    let year: Int
    let month: Int
    let day: Int

    init?(year: Int, month: Int, day: Int) {
        guard (1...12).contains(month), (1...31).contains(day) else { return nil }
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        let calendar = Calendar(identifier: .gregorian)
        guard let date = calendar.date(from: components),
              calendar.component(.day, from: date) == day else { return nil }
        self.year = year
        self.month = month
        self.day = day
    }

    init(_ date: Date, timeZone: TimeZone = .current) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        year = parts.year ?? 1970
        month = parts.month ?? 1
        day = parts.day ?? 1
    }

    func date(timeZone: TimeZone = .current, hour: Int = 0, minute: Int = 0) -> Date? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))
    }

    func adding(days: Int) -> ParserDay {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        let base = calendar.date(from: DateComponents(year: year, month: month, day: day)) ?? Date()
        let moved = calendar.date(byAdding: .day, value: days, to: base) ?? base
        return ParserDay(moved, timeZone: calendar.timeZone)
    }

    /// 1 = Monday … 7 = Sunday.
    var isoWeekday: Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        let base = calendar.date(from: DateComponents(year: year, month: month, day: day)) ?? Date()
        let weekday = calendar.component(.weekday, from: base)
        return weekday == 1 ? 7 : weekday - 1
    }

    var iso: String { String(format: "%04d-%02d-%02d", year, month, day) }

    static func < (lhs: ParserDay, rhs: ParserDay) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }
}
