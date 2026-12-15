import AppKit
import Observation
import ServiceManagement

@MainActor @Observable
final class Model {
    let demo: Bool
    private(set) var prefs = Preferences()
    private(set) var week: Date
    private(set) var sessions = [Session]()
    private(set) var storageReady = false
    private(set) var focusID: UUID?
    var focusShortcutAvailable = false
    private(set) var chromeStatus: String?
    var message: String?
    private(set) var loginStatus: SMAppService.Status = .notRegistered
    @ObservationIgnored private var db: Database?
    @ObservationIgnored private let monitor = Monitor()
    @ObservationIgnored private var recorder = Recorder()
    @ObservationIgnored private var predicting = false
    @ObservationIgnored private var lastPrediction: UUID?
    @ObservationIgnored private var lastCheckpoint = Date.distantPast
    @ObservationIgnored private var visible = false
    @ObservationIgnored private var latestWeek = Week.range(Date()).start

    init(demo: Bool = false) {
        self.demo = demo
        week = demo ? Week.shift(latestWeek, -1) : latestWeek
        do {
            let database = try demo ? Database() : Database.local()
            if demo { try SampleWeek.seed(database, week: week) }
            db = database
            prefs = try database.preferences()
            try prune()
            try load()
            storageReady = true
        } catch {
            message = error.localizedDescription
            return
        }
        guard !demo else { return }
        refreshLogin()
        monitor.preferences = { [weak self] in self?.prefs ?? Preferences(paused: true) }
        monitor.onSample = { [weak self] source, now, idle in self?.sample(source, at: now, idle: idle) }
        monitor.onChromeStatus = { [weak self] in self?.chromeStatus = $0 }
        monitor.onDayChange = { [weak self] in self?.dayChanged() }
        monitor.onSuspend = { [weak self] in self?.focusID = nil }
        monitor.start()
    }

    var range: DateInterval { Week.range(week) }
    var previousRange: DateInterval { Week.range(Week.shift(week, -1)) }
    var report: Report { Report(sessions, range: range, prefs: prefs) }
    var previous: Report { Report(sessions, range: previousRange, prefs: prefs) }
    var comparison: Report { Report(sessions, range: Week.comparison(for: range, now: .now), prefs: prefs) }
    var canCompare: Bool {
        // Loaded sessions are chronological. One session can straddle both weeks.
        guard let first = sessions.first, let last = sessions.last else { return false }
        return first.start < week && last.end > week
    }
    var hasComparableTime: Bool {
        guard canCompare, let first = sessions.first else { return false }
        return first.start < Week.comparison(for: range, now: .now).end
    }
    var isLatest: Bool { week >= latestWeek }
    var sampleWeek: Date { Week.shift(latestWeek, -1) }
    var tracking: Bool { storageReady && !prefs.paused }

    @discardableResult
    func toggleFocus() -> Bool {
        guard !demo, tracking, focusID != nil || monitor.available else { return false }
        let boundary = Date()
        focusID = focusID == nil ? UUID() : nil
        // Sample immediately, even when the foreground app hasn't changed.
        monitor.tick()
        // A stale or in-flight Chrome read can skip its callback. Never let the
        // old visit extend past the keypress in that case.
        if let current = recorder.current, current.focusID != focusID {
            sample(nil, at: boundary, idle: 0)
        }
        return tracking
    }

    private func load() throws {
        sessions = try db?.sessions(in: DateInterval(start: previousRange.start, end: range.end)) ?? []
    }

    func visibilityChanged(_ isVisible: Bool) {
        guard !demo, visible != isVisible else { return }
        visible = isVisible
        if isVisible {
            monitor.tick()
            do { try load() } catch { message = error.localizedDescription }
        }
    }

    func select(_ date: Date) {
        week = min(Week.range(date).start, latestWeek)
        do { try load() } catch { message = error.localizedDescription }
    }

    private func prune() throws {
        let cutoff = Week.calendar().date(byAdding: .day, value: -prefs.retentionDays, to: .now)!
        try db?.expireTitles(before: cutoff, prefs: prefs)
    }

    private func dayChanged() {
        let follow = isLatest
        latestWeek = Week.range(.now).start
        do { try prune() } catch { message = error.localizedDescription }
        select(follow ? latestWeek : week)
    }

    private func sample(_ source: Source?, at now: Date, idle: TimeInterval) {
        guard storageReady, let db else { return }
        let old = recorder.current?.id
        let saved = recorder.sample(source, at: now, idle: idle, prefs: prefs, focusID: focusID)
        guard var item = saved else { return }
        let ended = old != recorder.current?.id
        // Sample Chrome every five seconds, but avoid disk churn for a steady foreground app.
        guard ended || now.timeIntervalSince(lastCheckpoint) >= 30 else { return }
        if prefs.retentionDays == 0 { item.forgetTitle(prefs); recorder.update(item) }
        do {
            try db.save(item)
            lastCheckpoint = now
            if visible { replaceVisible(item) }
            if ended || item.duration >= 15 { predictIfNeeded(item) }
        } catch {
            message = error.localizedDescription
            recorder.reset()
            focusID = nil
            storageReady = false
        }
    }

    private func replaceVisible(_ item: Session) {
        guard item.start < range.end && item.end > previousRange.start else { return }
        if sessions.last?.id == item.id { sessions[sessions.count - 1] = item }
        else if let i = sessions.lastIndex(where: { $0.id == item.id }) { sessions[i] = item }
        else { sessions.append(item) }
    }

    private func predictIfNeeded(_ item: Session) {
        guard !predicting, lastPrediction != item.id, Classifier.needsPrediction(item, prefs),
              Prediction.available else { return }
        predicting = true
        lastPrediction = item.id
        Task {
            defer { predicting = false }
            guard let guess = await Prediction.classify(item.source), prefs.modelEnabled, let db else { return }
            do {
                guard var newest = try db.session(item.id), newest.source == item.source,
                      Classifier.needsPrediction(newest, prefs) else { return }
                newest.predicted = guess
                try db.save(newest)
                if var open = recorder.current, open.id == newest.id {
                    open.predicted = guess
                    recorder.update(open)
                }
                if visible { replaceVisible(newest) }
            } catch { message = error.localizedDescription }
        }
    }

    @discardableResult
    func configure(_ change: (inout Preferences) -> Void) -> Bool {
        guard storageReady, let db else { return false }
        var next = prefs
        change(&next)
        let retentionChanged = next.retentionDays != prefs.retentionDays
        do {
            try db.save(next)
            prefs = next
            if next.paused { focusID = nil }
            if retentionChanged {
                recorder.reset()
                try prune()
                try load()
            }
            if !demo { monitor.tick() }
            return true
        } catch { message = error.localizedDescription; return false }
    }

    @discardableResult
    func saveRule(_ rule: Rule) -> Bool {
        guard rule.labels.hasOverride, !rule.pattern.isEmpty else { return false }
        return configure { $0.upsertRule(rule) }
    }

    @discardableResult
    func edit(_ id: UUID, edits: Labels, note: String? = nil) -> Bool {
        do {
            guard storageReady, let db, var item = try db.session(id) else { return false }
            item.edits.category = edits.category
            if item.focusID != nil { item.edits.focus = edits.focus }
            if let note { item.setNote(note) }
            try db.save(item)
            recorder.update(item)
            replaceVisible(item)
            return true
        } catch {
            message = error.localizedDescription
            return false
        }
    }

    // Test fixtures and the offscreen preview can seed isolated history.
    func add(_ item: Session) throws {
        guard demo, let db, storageReady else { throw StorageError.database("Sample storage unavailable.") }
        guard item.end <= Date(), item.start < item.end else { throw StorageError.invalidTime }
        try db.save(item)
        select(item.start)
    }

    func delete(_ id: UUID) {
        do {
            try db?.delete(id)
            if recorder.current?.id == id { recorder.reset() }
            sessions.removeAll { $0.id == id }
        } catch { message = error.localizedDescription }
    }

    @discardableResult
    func clear() -> Bool {
        do {
            guard let db else { return false }
            try db.clearHistory()
            recorder.reset()
            focusID = nil
            sessions = []
            return true
        } catch { message = error.localizedDescription; return false }
    }

    func retryChrome() { if !demo { monitor.retryChrome() } }
    func refreshLogin() { if !demo { loginStatus = SMAppService.mainApp.status } }
    func setLogin(_ enabled: Bool) {
        guard !demo else { return }
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch { message = error.localizedDescription }
        refreshLogin()
    }
}
