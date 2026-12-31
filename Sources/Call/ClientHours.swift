import Foundation

/// Sunday = 1. A weekly wall-clock interval, inclusive start and exclusive end.
/// Admission passes never cross the next minute without a fresh time check.
package struct ClientHours: Codable, Equatable {
    package var weekday: Int
    package var start: Int
    package var end: Int
    package var zone: String
    package var expires: Int

    package init(weekday: Int, start: Int, end: Int, zone: String, expires: Int) {
        (self.weekday, self.start, self.end, self.zone, self.expires) = (weekday, start, end, zone, expires)
    }

    package var valid: Bool {
        (1...7).contains(weekday) && start >= 0 && start < end && end <= 1440 &&
        (1...Int(UInt32.max)).contains(expires) && (zone == "UTC" || TimeZone.knownTimeZoneIdentifiers.contains(zone))
    }

    package func deadline(_ now: Date = Date()) -> Date? {
        guard valid, let tz = TimeZone(identifier: zone), now.timeIntervalSince1970 < Double(expires) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = tz
        let parts = calendar.dateComponents([.weekday, .hour, .minute], from: now)
        guard parts.weekday == weekday, let hour = parts.hour, let minute = parts.minute,
              (start..<end).contains(hour * 60 + minute) else { return nil }
        return Date(timeIntervalSince1970: min(Double(expires), (floor(now.timeIntervalSince1970 / 60) + 1) * 60))
    }

    package func metadata(link: String) -> String? {
        struct Policy: Encodable { var link: String, hours: ClientHours }
        guard valid, let data = try? JSONEncoder().encode(Policy(link: link, hours: self)) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }
}
