import Foundation

/// Names the broker of a rate confirmation from a list of well-known brokers and their usual spellings.
enum BrokerDetector {

    private static let brokers: [(name: String, regex: Rx)] = [
        ("Amazon Relay", "amazon\\s*relay|relay\\.amazon"),
        ("C.H. Robinson", "c\\.?\\s?h\\.?\\s?robinson|\\bchrw\\b"),
        ("Total Quality Logistics (TQL)", "total\\s+quality\\s+logistics|\\btql\\b"),
        ("Coyote Logistics", "coyote"),
        ("Echo Global Logistics", "echo\\s+global|\\becho\\s+logistics"),
        ("J.B. Hunt", "j\\.?\\s?b\\.?\\s?hunt"),
        ("XPO Logistics", "\\bxpo"),
        ("RXO", "\\brxo\\b"),
        ("Landstar", "landstar"),
        ("Uber Freight", "uber\\s*freight"),
        ("Schneider", "schneider"),
        ("Arrive Logistics", "arrive\\s+logistics"),
        ("Hub Group", "hub\\s+group"),
        ("Sunteck", "sunteck"),
        ("GlobalTranz", "globaltranz"),
        ("Mode Transportation", "mode\\s+transportation"),
        ("Allen Lund", "allen\\s+lund"),
        ("Nolan Transportation Group", "nolan\\s+transportation|\\bntg\\b"),
        ("BlueGrace Logistics", "bluegrace"),
        ("Werner", "werner"),
        ("Knight-Swift", "knight[\\s-]swift"),
        ("Armstrong Transport", "armstrong\\s+transport"),
        ("Kirsch Transportation Services", "kirsch\\s+transportation"),
        ("Epes Logistics", "epes\\s+logistics"),
        ("Integrity Express Logistics", "integrity\\s+express"),
        ("Logistic Dynamics", "logistic\\s+dynamics"),
        ("American Diamond Logistics", "american\\s+diamond"),
        ("Drake Trans", "drake\\s+trans"),
        ("England Logistics", "england\\s+logistics"),
        ("Redwood Logistics", "redwood\\s+logistics"),
        ("Worldwide Express", "worldwide\\s+express"),
        ("Transplace", "transplace"),
    ].map { ($0.0, Rx($0.1)) }

    /// Amazon Relay trip texts carry no brand name, only a `T-…` trip id and `Loaded`/`Empty` stop markers.
    private static let relayTrip = Rx("\\bT-[0-9A-Z]{8,}\\b")
    private static let relayStop = Rx("(?m)^\\s*(?:Loaded|Empty)\\s*-\\s*(?:Preloaded|Drop|Live)")

    /// The broker whose name appears first in the text (letterheads come first), or nil.
    static func detect(_ text: String) -> String? {
        let hits = brokers.compactMap { broker -> (offset: Int, name: String)? in
            guard let hit = broker.regex.firstMatch(in: text) else { return nil }
            return (text.distance(from: text.startIndex, to: hit.range.lowerBound), broker.name)
        }
        if let first = hits.min(by: { $0.offset < $1.offset }) { return first.name }
        return relayTrip.containsMatch(in: text) && relayStop.containsMatch(in: text) ? "Amazon Relay" : nil
    }
}
