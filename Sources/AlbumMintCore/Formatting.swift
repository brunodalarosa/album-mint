import Foundation

public enum MintFormatting {
    public static func radiusLabel(meters: Double) -> String {
        let clamped = min(max(meters, PlaceFilter.minRadiusMeters), PlaceFilter.maxRadiusMeters)
        if clamped < 1000 {
            return "\(Int(clamped.rounded())) m"
        }
        let km = clamped / 1000.0
        if abs(km - km.rounded()) < 0.05 {
            return "\(Int(km.rounded())) km"
        }
        return String(format: "%.1f km", locale: Locale.current, km)
    }

    public static func timeLabel(minutes: Int) -> String {
        let clamped = min(max(minutes, 0), 1439)
        let hour = clamped / 60
        let minute = clamped % 60
        return String(format: "%02d:%02d", hour, minute)
    }

    public static func durationLabel(seconds: TimeInterval) -> String {
        let total = max(Int(seconds.rounded()), 0)
        let mins = total / 60
        let secs = total % 60
        return String(format: "%d:%02d", mins, secs)
    }
}
