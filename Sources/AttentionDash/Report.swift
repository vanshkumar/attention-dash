import Foundation

enum Week {
    static func calendar(_ zone: TimeZone = .current) -> Calendar {
        var cal = Calendar(identifier: .iso8601)
        cal.timeZone = zone
        return cal
    }
    static func range(_ date: Date, calendar: Calendar = calendar()) -> DateInterval {
        calendar.dateInterval(of: .weekOfYear, for: date)!
    }
    static func dates(starting start: Date, calendar cal: Calendar = calendar()) -> [Date] {
        (0..<7).map { cal.date(byAdding: .day, value: $0, to: start)! }
    }

    // A repeated local hour occupies one heatmap cell. Include both occurrences.
    static func hourRange(_ hour: Int, on day: Date, calendar cal: Calendar = calendar()) -> DateInterval? {
        guard let start = cal.date(bySettingHour: hour, minute: 0, second: 0, of: day,
                                   matchingPolicy: .strict, repeatedTimePolicy: .first),
              cal.isDate(start, inSameDayAs: day),
              let last = cal.date(bySettingHour: hour, minute: 0, second: 0, of: day,
                                  matchingPolicy: .strict, repeatedTimePolicy: .last),
              let end = cal.dateInterval(of: .hour, for: last)?.end else { return nil }
        return DateInterval(start: start, end: end)
    }

    static func shift(_ date: Date, _ weeks: Int) -> Date {
        calendar().date(byAdding: .weekOfYear, value: weeks, to: date)!
    }

    // Match the local weekday and clock time, including weeks of different lengths.
    static func comparison(for week: DateInterval, now: Date, calendar cal: Calendar = calendar()) -> DateInterval {
        let start = cal.date(byAdding: .weekOfYear, value: -1, to: week.start)!
        let cutoff = cal.date(byAdding: .weekOfYear, value: -1, to: now)!
        return DateInterval(start: start, end: now >= week.end ? week.start : min(week.start, max(start, cutoff)))
    }
}

struct Activity: Identifiable {
    var session: Session
    let category: Category
    var focus: Bool { session.includedFocusID != nil }
    var id: UUID { session.id }
    var duration: Double { session.duration }
    var source: Source { session.source }

    init(_ session: Session, prefs: Preferences) {
        self.session = session
        category = session.labels(prefs).category ?? .other
    }

    // Keep the session ID and labels on both sides of midnight. Edits still target the original.
    func forEachDay(in calendar: Calendar, _ visit: (Date, Activity) -> Void) {
        var part = self
        while part.session.start < session.end {
            let day = calendar.dateInterval(of: .day, for: part.session.start)!
            part.session.end = min(day.end, session.end)
            visit(day.start, part)
            part.session.start = part.session.end
        }
    }
}

struct Hour {
    var total = 0.0
    var focused = 0.0
    var categories: [Category: Double] = [:]
    var sources: [String: Double] = [:]

    mutating func add(_ part: Activity, seconds: Double) {
        total += seconds
        if part.focus { focused += seconds }
        categories[part.category, default: 0] += seconds
        sources[part.source.name, default: 0] += seconds
    }
}

struct Day: Identifiable {
    let date: Date
    var id: Date { date }
    var total = 0.0
    var categories: [Category: Double] = [:]
    var sources: [String: Double] = [:]
    var sourcesByCategory: [Category: [String: Double]] = [:]
    var hours = [Hour](repeating: Hour(), count: 24)
    var hourly: [Double] { hours.map(\.focused) }
    var focused: Double { hours.reduce(0) { $0 + $1.focused } }

    mutating func add(_ part: Activity, calendar cal: Calendar) {
        total += part.duration
        categories[part.category, default: 0] += part.duration
        sources[part.source.name, default: 0] += part.duration
        sourcesByCategory[part.category, default: [:]][part.source.name, default: 0] += part.duration
        // Advance in elapsed time but index by local hour, just like Week.hourRange.
        var cursor = part.session.start
        while cursor < part.session.end {
            let stop = min(part.session.end, cal.dateInterval(of: .hour, for: cursor)!.end)
            hours[cal.component(.hour, from: cursor)].add(part, seconds: stop.timeIntervalSince(cursor))
            cursor = stop
        }
    }
}

struct FocusBlock: Identifiable {
    let id: UUID
    let start: Date
    let end: Date
    let duration: Double
    let sources: [String]
    var interval: DateInterval { DateInterval(start: start, end: end) }
    var context: String {
        let more = sources.count > 3 ? " +\(sources.count - 3)" : ""
        return sources.prefix(3).joined(separator: " · ") + more
    }

    init(id: UUID, members: [Activity]) {
        self.id = id
        start = members.first!.session.start
        end = members.last!.session.end
        // Only recorded, included visits count. The interval can contain gaps.
        duration = members.reduce(0) { $0 + $1.duration }
        var totals: [String: Double] = [:]
        for member in members { totals[member.source.name, default: 0] += member.duration }
        sources = totals.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.map(\.key)
    }
}

struct Report {
    let range: DateInterval
    var entries = [Activity]()
    var categories: [Category: Double] = [:]
    var sources: [String: Double] = [:]
    var days: [Day]
    var blocks = [FocusBlock]()
    var total = 0.0
    var focused: Double { blocks.reduce(0) { $0 + $1.duration } }
    var focusedIDs: Set<UUID> { Set(entries.lazy.filter(\.focus).map(\.id)) }
    var recentActivity: Activity? {
        guard blocks.isEmpty else { return nil }
        return entries.last { $0.duration >= 60 || $0.session.note != nil }
    }

    init(_ sessions: [Session], range: DateInterval, prefs: Preferences, calendar cal: Calendar = Week.calendar()) {
        self.range = range
        days = Week.dates(starting: range.start, calendar: cal).map { Day(date: $0) }
        // Also accept sessions from neighboring weeks for the history comparison.
        entries = sessions.compactMap { s in
            s.clipped(to: range).map { Activity($0, prefs: prefs) }
        }.sorted { $0.session.start < $1.session.start }
        var groups = [UUID: [Activity]]()
        for entry in entries {
            let session = entry.session
            total += session.duration
            categories[entry.category, default: 0] += session.duration
            sources[entry.source.name, default: 0] += session.duration
            if let id = session.includedFocusID { groups[id, default: []].append(entry) }
            entry.forEachDay(in: cal) { date, part in
                let i = dayIndex(date, cal)
                days[i].add(part, calendar: cal)
            }
        }
        blocks = groups.map { FocusBlock(id: $0.key, members: $0.value) }.sorted { $0.start < $1.start }
    }

    private func dayIndex(_ date: Date, _ cal: Calendar) -> Int {
        min(6, max(0, cal.dateComponents([.day], from: range.start, to: cal.startOfDay(for: date)).day ?? 0))
    }
}

func duration(_ seconds: Double) -> String {
    let time = Int(max(0, seconds))
    if time == 0 { return seconds > 0 ? "<1s" : "0m" }
    if time < 60 { return "\(time)s" }
    let h = time / 3600, m = time / 60 % 60
    return h == 0 ? "\(m)m" : m == 0 ? "\(h)h" : "\(h)h \(m)m"
}
