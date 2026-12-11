import Foundation

/// Why a parser is not sure. The same codes are used on Android.
public enum ParseWarning: String, Codable, Hashable, Sendable {
    case ambiguousThreeDigitComma
    case repeatedSeparatorAsDecimal
    case ocrRepaired
    case accountingNegative
    case ambiguousDayMonth
    case inferredYear
    case crossCheckFailed
    case heuristicRepair
}

/// What the driver should see after a parse.
///
/// `autoAccept` fills the form quietly. `needsReview` still fills it, and the screen asks the
/// driver to check the uncertain fields. `reject` means there is nothing safe to fill.
public enum ParseDecision: String, Codable, Hashable, Sendable {
    case autoAccept
    case needsReview
    case reject
}

public struct ParseAssessment: Equatable, Sendable {
    public static let autoAcceptMinimum = 0.85

    public var confidence: Double
    public var warnings: [ParseWarning]
    public var uncertainFields: [String]
    public var decision: ParseDecision

    public init(confidence: Double, warnings: [ParseWarning], uncertainFields: [String], decision: ParseDecision) {
        self.confidence = confidence
        self.warnings = warnings
        self.uncertainFields = uncertainFields
        self.decision = decision
    }

    /// Confidence comes from the caller (a cross-check, not a hard-coded "high").
    /// At or above 0.85 with a passing cross-check, the field is quiet.
    /// Below 0.85 the value is still filled and the uncertain fields are highlighted.
    /// A missing value is the only silent rejection.
    public static func assess(
        confidence: Double,
        warnings: [ParseWarning] = [],
        uncertainFields: [String] = [],
        hasValue: Bool = true,
        crossCheckPassed: Bool = true
    ) -> ParseAssessment {
        let clamped = min(1, max(0, confidence.isFinite ? confidence : 0))
        var notes = warnings
        var fields = uncertainFields
        if !crossCheckPassed, !notes.contains(.crossCheckFailed) {
            notes.append(.crossCheckFailed)
        }
        let decision: ParseDecision
        if !hasValue {
            decision = .reject
        } else if clamped >= autoAcceptMinimum && crossCheckPassed && fields.isEmpty && !notes.contains(.ocrRepaired) {
            decision = .autoAccept
        } else {
            decision = .needsReview
            if fields.isEmpty, !crossCheckPassed {
                fields = ["crossCheck"]
            }
        }
        return ParseAssessment(confidence: clamped, warnings: notes, uncertainFields: fields, decision: decision)
    }
}

/// Arithmetic checks shared by diesel, service receipts, paychecks and loads.
public enum CrossCheck {
    public static func product(
        _ left: Double,
        _ right: Double,
        equals total: Double,
        absoluteTolerance: Double = 0.05
    ) -> Bool {
        guard left.isFinite, right.isFinite, total.isFinite else { return false }
        return abs((left * right) - total) <= absoluteTolerance
    }

    public static func sum(
        _ parts: [Double],
        equals total: Double,
        absoluteTolerance: Double = 0.05
    ) -> Bool {
        guard total.isFinite, parts.allSatisfy(\.isFinite) else { return false }
        let combined = parts.reduce(0, +)
        return abs(combined - total) <= absoluteTolerance
    }

    /// Confidence after a cross-check. A miss is 0.4 so the screen asks the driver to look.
    public static func confidence(base: Double, passed: Bool) -> Double {
        let start = min(1, max(0, base.isFinite ? base : 0))
        return passed ? start : min(start, 0.4)
    }
}
