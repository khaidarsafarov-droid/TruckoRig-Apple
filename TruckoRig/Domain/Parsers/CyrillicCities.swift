import Foundation

/// Russian spellings of common US freight cities (`Чикаго`, `Даллас`, `Лос-Анджелес`) mapped to `City, ST`.
/// Only names in this closed list are rewritten, so Russian label words (Погрузка, Выгрузка, Ставка, Миль) can
/// never become a city. Used on dispatcher chat text only. Port of Android `CyrillicCities` (#527).
enum CyrillicCities {
    private static let entries = "Чикаго=Chicago,IL|Даллас=Dallas,TX|Хьюстон=Houston,TX|Остин=Austin,TX|" +
        "Сан-Антонио=San Antonio,TX|Ларедо=Laredo,TX|Эль-Пасо=El Paso,TX|Атланта=Atlanta,GA|" +
        "Саванна=Savannah,GA|Майами=Miami,FL|Орландо=Orlando,FL|Тампа=Tampa,FL|Джексонвилл=Jacksonville,FL|" +
        "Нашвилл=Nashville,TN|Мемфис=Memphis,TN|Лос-Анджелес=Los Angeles,CA|Сан-Диего=San Diego,CA|" +
        "Сан-Франциско=San Francisco,CA|Сакраменто=Sacramento,CA|Денвер=Denver,CO|Финикс=Phoenix,AZ|" +
        "Лас-Вегас=Las Vegas,NV|Сиэтл=Seattle,WA|Детройт=Detroit,MI|Кливленд=Cleveland,OH|" +
        "Колумбус=Columbus,OH|Цинциннати=Cincinnati,OH|Индианаполис=Indianapolis,IN|Луисвилл=Louisville,KY|" +
        "Шарлотт=Charlotte,NC|Нью-Йорк=New York,NY|Бостон=Boston,MA|Филадельфия=Philadelphia,PA|" +
        "Питтсбург=Pittsburgh,PA|Балтимор=Baltimore,MD|Ньюарк=Newark,NJ|Канзас-Сити=Kansas City,MO|" +
        "Сент-Луис=St. Louis,MO|Миннеаполис=Minneapolis,MN|Милуоки=Milwaukee,WI|Омаха=Omaha,NE|" +
        "Оклахома-Сити=Oklahoma City,OK|Бирмингем=Birmingham,AL|Новый Орлеан=New Orleans,LA|" +
        "Солт-Лейк-Сити=Salt Lake City,UT|Бойсе=Boise,ID"

    private static func key(_ name: String) -> String {
        name.lowercased().replacingOccurrences(of: "[-\\s]+", with: " ", options: .regularExpression)
    }

    private static let cities: [String: (city: String, state: String)] = {
        var map: [String: (city: String, state: String)] = [:]
        for entry in entries.split(separator: "|") {
            let sides = entry.split(separator: "=")
            let english = sides[1].split(separator: ",")
            map[key(String(sides[0]))] = (String(english[0]), String(english[1]))
        }
        return map
    }()

    private static let pattern: Rx = {
        let names = cities.keys.sorted { $0.count > $1.count }.map { name in
            name.split(separator: " ").map { NSRegularExpression.escapedPattern(for: String($0)) }
                .joined(separator: "[-\\s]+")
        }
        return Rx("(?<![\\p{L}\\p{N}])(?:" + names.joined(separator: "|") + ")(?![\\p{L}\\p{N}])")
    }()
    private static let stateFollows = Rx("^,?\\s?[A-Z]{2}(?![A-Za-z])", options: [])

    /// `raw` with each known Russian city replaced by its English name (and its usual state when none follows).
    static func toLatin(_ raw: String) -> String {
        guard raw.unicodeScalars.contains(where: { (0x0400...0x04FF).contains($0.value) }) else { return raw }
        var out = raw
        for match in pattern.matches(in: raw).reversed() {
            guard let place = cities[key(String(raw[match.range]))] else { continue }
            let after = String(raw[match.range.upperBound...])
            let replacement = stateFollows.containsMatch(in: after) ? place.city : "\(place.city), \(place.state)"
            out.replaceSubrange(match.range, with: replacement)
        }
        return out
    }
}
