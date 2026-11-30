import Foundation

/// HTTP dates (RFC 9110 §5.6.7). Generated in the preferred IMF-fixdate form:
/// `Sun, 06 Nov 1994 08:49:37 GMT`.
public enum HTTPDate {
    private static let weekdays = [
        "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat",
    ]

    private static let months = [
        "Jan", "Feb", "Mar", "Apr", "May", "Jun",
        "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
    ]

    /// IMF-fixdate for `date`, truncated to the second, in GMT.
    public static func imfFixdate(
        _ date: Date
    ) -> String {
        var seconds = time_t(
            date.timeIntervalSince1970.rounded(
                .down
            )
        )

        var parts = tm()

        guard gmtime_r(
            &seconds,
            &parts
        ) != nil else {
            return "Thu, 01 Jan 1970 00:00:00 GMT"
        }

        func twoDigits(
            _ value: Int32
        ) -> String {
            value < 10 ? "0\(value)" : "\(value)"
        }

        let year = String(
            parts.tm_year + 1900
        )

        return weekdays[Int(parts.tm_wday)]
            + ", "
            + twoDigits(parts.tm_mday)
            + " "
            + months[Int(parts.tm_mon)]
            + " "
            + String(repeating: "0", count: max(0, 4 - year.count))
            + year
            + " "
            + twoDigits(parts.tm_hour)
            + ":"
            + twoDigits(parts.tm_min)
            + ":"
            + twoDigits(parts.tm_sec)
            + " GMT"
    }
}
