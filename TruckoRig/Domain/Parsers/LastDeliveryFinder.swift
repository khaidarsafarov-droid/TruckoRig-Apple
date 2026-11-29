import Foundation

/// Multi-stop rate cons (`Stop 2: Delivery … Stop 3: Delivery`): the load ends at the last delivery stop. Returns
/// "City, ST" of the highest-numbered delivery stop when the text has at least two. Port of Android. `firstPickup`
/// reads the lowest-numbered `Stop 1: Pick Up` section of the same layout.
enum LastDeliveryFinder {
    private static let windowLines = 8
    private static let stopNumber = "^\\s*stop\\s*#?\\s*(\\d{1,2})\\s*[:\\-]?\\s*"
    private static let header = Rx(stopNumber + "(?:delivery|drop|consignee|receiver|unload)")
    private static let pickupHeader = Rx(stopNumber + "(?:pick\\s*-?\\s*up|shipper|origin|load\\b)")
    private static let anyStop = Rx("^\\s*stop\\s*#?\\s*\\d{1,2}\\b")
    private static let cityState = Rx(
        "\\b(\(CityLetters.capWord)(?: \(CityLetters.capWord)){0,2}),\\s*([A-Z]{2})\\b", options: []
    )

    static func find(_ text: String) -> String? {
        let lines = text.components(separatedBy: "\n")
        let deliveries = lines.enumerated().compactMap { index, line -> (Int, Int)? in
            header.firstMatch(in: line).flatMap { Int($0.groupOrEmpty(1)) }.map { (index, $0) }
        }
        guard deliveries.count >= 2, let start = deliveries.max(by: { $0.1 < $1.1 })?.0 else { return nil }
        return place(after: start, in: lines)
    }

    static func firstPickup(_ text: String) -> String? {
        let lines = text.components(separatedBy: "\n")
        let numbered = lines.filter { anyStop.containsMatch(in: $0) }.count
        let pickups = lines.enumerated().compactMap { index, line -> (Int, Int)? in
            pickupHeader.firstMatch(in: line).flatMap { Int($0.groupOrEmpty(1)) }.map { (index, $0) }
        }
        guard numbered >= 2, let start = pickups.min(by: { $0.1 < $1.1 })?.0 else { return nil }
        return place(after: start, in: lines)
    }

    private static func place(after start: Int, in lines: [String]) -> String? {
        for line in lines[(start + 1)..<min(lines.count, start + 1 + windowLines)] {
            if anyStop.containsMatch(in: line) { break }
            if let m = cityState.matches(in: line).first(where: { StateCodes.all.contains($0.groupOrEmpty(2)) }) {
                return "\(m.groupOrEmpty(1)), \(m.groupOrEmpty(2))"
            }
        }
        return nil
    }
}
