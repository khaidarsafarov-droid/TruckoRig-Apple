import Foundation

/// Broker documents laid out as one block per stop (`SHIPPER #1:` / `RECEIVER #2:`, `Shipper :1` / `Consignee # 1`,
/// `Shipper Name:` / `Consignee Name:`, `PU 1 Name:` / `SO 2 Name:`, `PU 09/24/18 |` rows). Port of Android
/// `StopBlockExtractor`: the city of each block comes from its `City, ST 12345` line; billing/broker/carrier
/// addresses outside a block are never used. Delivery = receiver block with the latest date (last when undated).
enum StopBlockExtractor {

    private static let pickupHeader = Rx(
        "^\\s*(?:SHIPPER\\s*#?\\s*:?\\s*\\d+\\s*:?|Shipper\\s+Name\\s*:|PU\\s*\\d+\\s+Name\\s*:|" +
            "PU\\s+\\d{1,2}/\\d{1,2}/\\d{2,4})"
    )
    private static let deliveryHeader = Rx(
        "^\\s*(?:RECEIVER\\s*#?\\s*\\d+\\s*:|CONSIGNEE\\s*#?\\s*:?\\s*\\d+|Consignee\\s+Name\\s*:|" +
            "S[O0]\\s*\\d+\\s+Name\\s*:|(?:SO|S[O0I1]\\S{0,2}|DEL|DO)\\s+\\d{1,2}/\\d{1,2}/\\d{2,4})"
    )
    private static let sectionEnd = Rx(
        "^\\s*(?:Rate Details|Payment|Total\\b|Notes\\b|Driving Directions|Instructions|Detention)"
    )
    private static let word = "[\(CityLetters.lo)][\(CityLetters.lo).']*"
    private static let city = "(\(word)(?: \(word)){0,2})"
    private static let lead = "(?:^|\\s{2,}|[|:]\\s*|\\d\\s)"
    private static let withComma = Rx(
        "\(lead)\(city)\\s*,\\s*([A-Za-z]{2}|[\(CityLetters.lo)]+(?: [\(CityLetters.lo)]+)?)\\s+" +
            "\\d{5}(?:-\\d{4})?\\b", options: []
    )
    private static let noComma = Rx("\(lead)\(city)\\s+([A-Z]{2})\\s+\\d{5}(?:-\\d{4})?\\b", options: [])
    /// Overlapping PDF columns can glue the state onto the city: `SOUTH PLAINFIELNJ 07080`.
    private static let glued = Rx(
        "\(lead)([A-Z][A-Z.']*(?: [A-Z][A-Z.']*){0,2}?)([A-Z]{2})\\s+\\d{5}(?:-\\d{4})?\\b", options: []
    )
    private static let slashDate = Rx("\\b(\\d{1,2})/(\\d{1,2})/(\\d{2}|\\d{4})\\b")
    private static let isoDate = Rx("\\b(\\d{4})-(\\d{2})-(\\d{2})\\b")
    private static let maxBlockLines = 12

    private struct Block {
        let pickup: Bool
        var lines: [String]
    }

    static func extract(_ text: String) -> (pickup: String?, delivery: String?)? {
        let blocks = blocks(text.components(separatedBy: "\n"))
        guard blocks.contains(where: \.pickup), blocks.contains(where: { !$0.pickup }) else { return nil }
        let pickup = blocks.filter(\.pickup).lazy.compactMap(cityOf).first
        let deliveries = blocks.filter { !$0.pickup }.compactMap { block in cityOf(block).map { ($0, dateOf(block)) } }
        let delivery: String?
        if deliveries.allSatisfy({ $0.1 != nil }) {
            delivery = deliveries.max { ($0.1 ?? .distantPast) < ($1.1 ?? .distantPast) }?.0
        } else {
            delivery = deliveries.last?.0
        }
        return pickup == nil && delivery == nil ? nil : (pickup, delivery)
    }

    private static func blocks(_ lines: [String]) -> [Block] {
        var out: [Block] = []
        var current: Block?
        for line in lines {
            let isPickup = pickupHeader.containsMatch(in: line)
            let isDelivery = !isPickup && deliveryHeader.containsMatch(in: line)
            if isPickup || isDelivery {
                if let done = current { out.append(done) }
                current = Block(pickup: isPickup, lines: [line])
            } else if sectionEnd.containsMatch(in: line) {
                if let done = current { out.append(done) }
                current = nil
            } else {
                current?.lines.append(line)
            }
            if let open = current, open.lines.count >= maxBlockLines {
                out.append(open)
                current = nil
            }
        }
        if let done = current { out.append(done) }
        return out
    }

    private static func cityOf(_ block: Block) -> String? {
        for line in block.lines {
            guard let m = withComma.firstMatch(in: line) ?? noComma.firstMatch(in: line) ?? glued.firstMatch(in: line),
                  let state = stateCode(m.groupOrEmpty(2)) else { continue }
            return "\(m.groupOrEmpty(1)), \(state)"
        }
        return nil
    }

    private static func stateCode(_ raw: String) -> String? {
        let upper = raw.trimmingCharacters(in: .whitespaces).uppercased()
        return upper.count == 2 ? (StateCodes.all.contains(upper) ? upper : nil) : StateCodes.byName[upper]
    }

    private static func dateOf(_ block: Block) -> Date? {
        for line in block.lines {
            if let m = isoDate.firstMatch(in: line), let y = Int(m.groupOrEmpty(1)), let mo = Int(m.groupOrEmpty(2)),
               let d = Int(m.groupOrEmpty(3)), let day = ParserDay(year: y, month: mo, day: d) {
                return day.date()
            }
            if let m = slashDate.firstMatch(in: line), let mo = Int(m.groupOrEmpty(1)), let d = Int(m.groupOrEmpty(2)),
               let y = Int(m.groupOrEmpty(3)), let day = ParserDay(year: y < 100 ? y + 2000 : y, month: mo, day: d) {
                return day.date()
            }
        }
        return nil
    }
}
