import Foundation

/// The one dash reading for the truck. Deadhead that the journal never saw is `offsetMiles`.
public struct TruckOdometerState: Equatable, Sendable {
    public var reading: Double
    public var offsetMiles: Double
    public var calibratedAt: Int64

    public init(reading: Double, offsetMiles: Double, calibratedAt: Int64) {
        self.reading = reading
        self.offsetMiles = offsetMiles
        self.calibratedAt = calibratedAt
    }
}

public enum TruckOdometerCalibration {
    /// `appEstimates` are journal odometers with no deadhead offset applied yet.
    public static func calibrate(
        dashMiles: Double,
        appEstimates: [Double],
        nowMillis: Int64
    ) -> TruckOdometerState {
        let baseline = appEstimates.max() ?? dashMiles
        let offset = max(0, dashMiles - baseline)
        return TruckOdometerState(reading: max(0, dashMiles), offsetMiles: offset, calibratedAt: nowMillis)
    }

    /// Deadhead applies to reminders whose service day is before the calibration day.
    /// A reminder rolled forward today already starts from the dash reading.
    public static func untrackedMiles(
        taskStart: String,
        state: TruckOdometerState?,
        calendar: Calendar
    ) -> Double {
        guard let state, state.offsetMiles > 0 else { return 0 }
        let day = MaintenanceMileage.isoDay(
            Date(timeIntervalSince1970: Double(state.calibratedAt) / 1_000),
            calendar: calendar
        )
        if String(taskStart.prefix(10)) < day { return state.offsetMiles }
        return 0
    }
}
