import Foundation

/// A napi lista naphatára a backend szerződése szerint: Europe/Budapest.
///
/// Az API a `GET /v1/day/{date}` dátumot Budapest szerint értelmezi, ezért a
/// kliensnek ugyanezt a naptárat kell használnia a kért naphoz és a
/// nap-léptetéshez. Különben egy nem budapesti gépen a „Ma” gomb más napot
/// kérne, mint amit a backend megjelenít.
public enum DayBoundary {
    public static let timeZone: TimeZone =
        TimeZone(identifier: "Europe/Budapest")
            ?? TimeZone(secondsFromGMT: 3600)
            ?? .current

    public static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.locale = Locale(identifier: "hu_HU")
        calendar.firstWeekday = 2
        return calendar
    }

    /// A nap-kulcs pontosan úgy, ahogy az API várja (`YYYY-MM-DD`).
    public static func dateKey(for date: Date) -> String {
        keyFormatter.string(from: date)
    }

    /// Ugyanaz a kulcs egy megadott naptár időzónájával. A HTTP-szolgáltatások
    /// ezen keresztül formáznak, így a nap-kulcsnak egyetlen implementációja van.
    public static func dateKey(for date: Date, using calendar: Calendar) -> String {
        if calendar.timeZone == timeZone {
            return dateKey(for: date)
        }
        return formatter(for: calendar.timeZone).string(from: date)
    }

    /// A napi kártya kezdés-feliratának időzóna-jelölése. A kártya órája
    /// ugyanebben a naptárban jár, ezért a felirat is ehhez a zónához tartozik
    /// (ugyanaz a megnevezés, mint a hero és az adatlap „Időpont” sora).
    public static var kickoffZoneLabel: String {
        DetailPresentation.kickoffZoneLabel(timeZone)
    }

    /// Magyar rövid napfelirat („nov. 30.”) a naphatár naptára szerint.
    /// A napi kártya dátum-felirata ezt használja, hogy a csoport fejlécével
    /// (szintén Budapest-nap) ugyanazt a napot mutassa — akkor is, ha a gép
    /// időzónája nem budapesti.
    public static func shortDayLabel(for date: Date, timeZone: TimeZone? = nil) -> String {
        shortDayFormatter(for: timeZone ?? Self.timeZone).string(from: date)
    }

    /// „HH:mm” óra ugyanabban a naptárban, mint a `shortDayLabel`.
    public static func clockLabel(for date: Date, timeZone: TimeZone? = nil) -> String {
        clockFormatter(for: timeZone ?? Self.timeZone).string(from: date)
    }

    private static func shortDayFormatter(for timeZone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "hu_HU")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "MMM d."
        return formatter
    }

    private static func clockFormatter(for timeZone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "hu_HU")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "HH:mm"
        return formatter
    }

    /// A gép időzónájától független „ez a nap ma Budapesten?” kérdés.
    public static func isToday(_ date: Date, now: Date = Date()) -> Bool {
        calendar.isDate(date, inSameDayAs: now)
    }

    public static func addingDays(_ days: Int, to date: Date) -> Date {
        calendar.date(byAdding: .day, value: days, to: date) ?? date
    }

    private static let keyFormatter = formatter(for: timeZone)

    private static func formatter(for timeZone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }
}
