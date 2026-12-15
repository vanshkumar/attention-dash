import Foundation

/// A single open interval. Each tick advances its end without crediting offline gaps.
struct Recorder {
    private(set) var current: Session?
    private(set) var lastTick: Date?
    static let maximumGap: TimeInterval = 15

    mutating func sample(_ source: Source?, at now: Date, idle: TimeInterval, prefs: Preferences,
                         focusID: UUID? = nil) -> Session? {
        let limit = Double(prefs.idleMinutes * 60)
        let allowed = idle < limit && !prefs.paused && source.map { !prefs.excludes($0) } == true
        let next = allowed ? source : nil
        let gap = lastTick.map { now.timeIntervalSince($0) } ?? 0
        let continuous = gap >= 0 && gap <= Self.maximumGap
        var finished: Session?
        if var prior = current {
            // A long gap can fall between disk checkpoints. Flush only the time
            // already observed before the gap, without extending across it.
            if continuous {
                let boundary = now.addingTimeInterval(-max(0, idle - limit))
                prior.end = max(prior.end, boundary)
            }
            if prior.duration > 0 { finished = prior }
            current = prior
        }
        if !continuous || next != current?.source || current?.focusID != focusID {
            current = next.map { Session(start: now, end: now, source: $0, focusID: focusID) }
        }
        lastTick = now
        return finished
    }

    mutating func reset() {
        current = nil
        lastTick = nil
    }

    mutating func update(_ item: Session) {
        if current?.id == item.id { current = item }
    }
}
