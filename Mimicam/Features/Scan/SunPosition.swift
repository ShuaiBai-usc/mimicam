// Where the sun is, from latitude, longitude and time, with the NOAA solar
// position formulas (the ones behind the NOAA Solar Calculator). No network.
// Owner: P4. Task card: Docs/tasks/P4-07.md
//
// Checked against the pysolar library at USC (34.0224, -118.2851), Dec 7 2026 PST:
//   09:00  azimuth 139.37  elevation 21.15
//   12:00  azimuth 184.21  elevation 33.21
//   16:00  azimuth 236.51  elevation  7.12
// within 0.02°; near the horizon refraction models differ by up to 0.3°.
// Golden hour that day starts at about 16:08.

import Foundation

enum SunPosition {
    struct Reading: Equatable {
        /// Compass degrees: 0 north, 90 east, 180 south, 270 west.
        var azimuth: Double
        /// Degrees above the horizon; negative after sunset.
        var elevation: Double
    }

    static func reading(date: Date, latitude: Double, longitude: Double) -> Reading {
        let julianDay = date.timeIntervalSince1970 / 86_400 + 2_440_587.5
        let t = (julianDay - 2_451_545) / 36_525

        let meanLongitude = (280.46646 + t * (36_000.76983 + t * 0.0003032)).truncatingRemainder(dividingBy: 360)
        let meanAnomaly = 357.52911 + t * (35_999.05029 - 0.0001537 * t)
        let eccentricity = 0.016708634 - t * (0.000042037 + 0.0000001267 * t)
        let m = radians(meanAnomaly)
        let center = sin(m) * (1.914602 - t * (0.004817 + 0.000014 * t))
            + sin(2 * m) * (0.019993 - 0.000101 * t)
            + sin(3 * m) * 0.000289
        let trueLongitude = meanLongitude + center
        let omega = 125.04 - 1_934.136 * t
        let apparentLongitude = trueLongitude - 0.00569 - 0.00478 * sin(radians(omega))
        let meanObliquity = 23 + (26 + (21.448 - t * (46.815 + t * (0.00059 - t * 0.001813))) / 60) / 60
        let obliquity = meanObliquity + 0.00256 * cos(radians(omega))
        let declination = asin(sin(radians(obliquity)) * sin(radians(apparentLongitude)))

        let y = pow(tan(radians(obliquity) / 2), 2)
        let l0 = radians(meanLongitude)
        let equationOfTime = 4 * degrees(
            y * sin(2 * l0)
                - 2 * eccentricity * sin(m)
                + 4 * eccentricity * y * sin(m) * cos(2 * l0)
                - 0.5 * y * y * sin(4 * l0)
                - 1.25 * eccentricity * eccentricity * sin(2 * m))   // minutes

        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let parts = utc.dateComponents([.hour, .minute, .second, .nanosecond], from: date)
        let minutes = Double(parts.hour ?? 0) * 60 + Double(parts.minute ?? 0)
            + (Double(parts.second ?? 0) + Double(parts.nanosecond ?? 0) / 1e9) / 60
        var trueSolarTime = (minutes + equationOfTime + 4 * longitude).truncatingRemainder(dividingBy: 1440)
        if trueSolarTime < 0 { trueSolarTime += 1440 }
        var hourAngle = trueSolarTime / 4 - 180
        if hourAngle < -180 { hourAngle += 360 }

        let lat = radians(latitude)
        let cosZenith = min(1, max(-1, sin(lat) * sin(declination) + cos(lat) * cos(declination) * cos(radians(hourAngle))))
        let zenith = acos(cosZenith)
        var elevation = 90 - degrees(zenith)
        elevation += refraction(elevation)

        var azimuth: Double
        let denominator = cos(lat) * sin(zenith)
        if abs(denominator) > 0.001 {
            let cosAzimuth = min(1, max(-1, (sin(lat) * cos(zenith) - sin(declination)) / denominator))
            let a = degrees(acos(cosAzimuth))
            azimuth = hourAngle > 0 ? (a + 180).truncatingRemainder(dividingBy: 360)
                                    : (540 - a).truncatingRemainder(dividingBy: 360)
        } else {
            azimuth = latitude > 0 ? 180 : 0
        }
        return Reading(azimuth: azimuth, elevation: elevation)
    }

    // MARK: Words for the Your light summary

    /// "North", "South-west", from a compass bearing.
    static func compassName(_ azimuth: Double) -> String {
        let names = ["North", "North-east", "East", "South-east", "South", "South-west", "West", "North-west"]
        let index = Int(((azimuth + 22.5).truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) / 45)
        return names[min(names.count - 1, max(0, index))]
    }

    enum Quality: Equatable {
        case tooDark, goldenHour, soft, hard

        var title: String {
            switch self {
            case .tooDark: "Too dark"
            case .goldenHour: "Golden hour"
            case .soft: "Soft side light"
            case .hard: "Hard light"
            }
        }

        var advice: String {
            switch self {
            case .tooDark: "The sun is down. Wait for morning or shoot indoors."
            case .goldenHour: "Warm, low sun. Best light for this shot."
            case .soft: "Low sun from the side. Good for most shots."
            case .hard: "Sun is high. Look for open shade or use a diffuser."
            }
        }
    }

    /// Task card P4-07: below 0° too dark, 0–6° golden hour, 6–30° soft, above 30° hard.
    static func quality(elevation: Double) -> Quality {
        if elevation < 0 { return .tooDark }
        if elevation < 6 { return .goldenHour }
        if elevation < 30 { return .soft }
        return .hard
    }

    /// "Starts 4:32 PM", "Ends 7:58 AM", "Now" or "Tomorrow morning", in the device's time zone.
    static func goldenHourText(date: Date, latitude: Double, longitude: Double) -> String {
        let calendar = Calendar.current
        let dayStart = calendar.startOfDay(for: date)
        // Elevation every 2 minutes through the local day.
        var samples: [(Date, Double)] = []
        for step in 0..<720 {
            let time = dayStart.addingTimeInterval(Double(step) * 120)
            samples.append((time, reading(date: time, latitude: latitude, longitude: longitude).elevation))
        }
        guard let noon = samples.max(by: { $0.1 < $1.1 }) else { return "—" }
        // Morning golden hour ends when the sun climbs past 6°; evening starts when it drops below 6°.
        let morningEnd = samples.first { $0.0 < noon.0 && $0.1 >= 6 }?.0
        let eveningStart = samples.first { $0.0 > noon.0 && $0.1 < 6 }?.0
        let eveningEnd = samples.first { $0.0 > noon.0 && $0.1 < -4 }?.0

        let format = DateFormatter()
        format.timeStyle = .short
        format.dateStyle = .none

        let now = reading(date: date, latitude: latitude, longitude: longitude).elevation
        if now >= -4, now < 6 { return "Now" }
        if let morningEnd, date < morningEnd { return "Ends \(format.string(from: morningEnd))" }
        if let eveningStart, date < eveningStart { return "Starts \(format.string(from: eveningStart))" }
        if let eveningEnd, date < eveningEnd { return "Now" }
        return "Tomorrow morning"
    }

    // MARK: Math

    /// Atmospheric refraction near the horizon, as in the NOAA calculator (degrees).
    private static func refraction(_ elevation: Double) -> Double {
        if elevation > 85 { return 0 }
        let te = tan(radians(elevation))
        let arcSeconds: Double
        if elevation > 5 {
            arcSeconds = 58.1 / te - 0.07 / pow(te, 3) + 0.000086 / pow(te, 5)
        } else if elevation > -0.575 {
            arcSeconds = 1735 + elevation * (-518.2 + elevation * (103.4 + elevation * (-12.79 + elevation * 0.711)))
        } else {
            arcSeconds = -20.772 / te
        }
        return arcSeconds / 3600
    }

    private static func radians(_ degrees: Double) -> Double { degrees * .pi / 180 }
    private static func degrees(_ radians: Double) -> Double { radians * 180 / .pi }
}
