import Foundation

/// A stable tag for history filters. Keywords match shop text when the driver did not pick a tag.
public struct MaintenanceCategory: Equatable, Sendable, Identifiable {
    public var id: String
    public var keywords: [String]

    public init(id: String, keywords: [String]) {
        self.id = id
        self.keywords = keywords
    }
}

public struct MaintenanceHistoryQuery: Equatable, Sendable {
    public var text: String
    public var year: Int?
    public var categoryID: String?

    public init(text: String = "", year: Int? = nil, categoryID: String? = nil) {
        self.text = text
        self.year = year
        self.categoryID = categoryID
    }
}

public enum MaintenanceHistory {
    public static let categories: [MaintenanceCategory] = [
        MaintenanceCategory(id: "oil", keywords: ["oil", "масл"]),
        MaintenanceCategory(id: "pm", keywords: ["pm", "preventive", "то-"]),
        MaintenanceCategory(id: "tires", keywords: ["tire", "tyre", "шин"]),
        MaintenanceCategory(id: "airDryer", keywords: ["air dryer", "dryer", "осушител"]),
        MaintenanceCategory(id: "dot", keywords: ["dot", "inspection", "осмотр"]),
        MaintenanceCategory(id: "dpf", keywords: ["dpf", "сажев"]),
    ]

    public static func matching(_ visits: [MaintenanceVisit], query: MaintenanceHistoryQuery) -> [MaintenanceVisit] {
        visits.filter { visit in
            if let year = query.year, !visit.serviceDate.hasPrefix(String(format: "%04d", year)) {
                return false
            }
            if let categoryID = query.categoryID, !matchesCategory(visit, id: categoryID) {
                return false
            }
            let needle = query.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if needle.isEmpty { return true }
            return haystack(visit).localizedStandardContains(needle)
        }
    }

    public static func years(in visits: [MaintenanceVisit]) -> [Int] {
        let found = Set(visits.compactMap { visit -> Int? in
            guard visit.serviceDate.count >= 4 else { return nil }
            return Int(visit.serviceDate.prefix(4))
        })
        return found.sorted(by: >)
    }

    private static func matchesCategory(_ visit: MaintenanceVisit, id: String) -> Bool {
        if visit.category == id || visit.lines.contains(where: { $0.category == id }) { return true }
        guard let category = categories.first(where: { $0.id == id }) else { return false }
        let text = haystack(visit)
        return category.keywords.contains { keyword in
            text.range(of: keyword, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }

    private static func haystack(_ visit: MaintenanceVisit) -> String {
        var parts = [visit.shopName, visit.notes ?? ""]
        for line in visit.lines {
            parts.append(line.description)
            parts.append(line.ocrText ?? "")
            parts.append(line.notes ?? "")
        }
        return parts.joined(separator: "\n")
    }
}
