import Foundation
import AppKit
import Testing
@testable import AttentionDash

private let editor = Source(bundle: "com.apple.dt.Xcode", app: "Xcode")
private let chat = Source(bundle: "com.tinyspeck.slackmacgap", app: "Slack")
private let doc = Source.web(url: "https://developer.apple.com/docs/abc?a=b", title: "Swift", saveTitle: true)
private let base = Date(timeIntervalSinceReferenceDate: 800_000_000)
private let range = Week.range(base)
private func at(_ seconds: Int) -> Date { range.start.addingTimeInterval(Double(seconds)) }
private func item(_ start: Int, _ end: Int, _ source: Source = editor, focusID: UUID? = nil) -> Session {
    Session(start: at(start), end: at(end), source: source, focusID: focusID)
}
private func report(_ sessions: [Session], prefs: Preferences = Preferences()) -> Report {
    Report(sessions, range: range, prefs: prefs)
}

@Suite struct TrackingTests {
    @Test func switchingAndCheckpoints() throws {
        let db = try Database()
        let prefs = Preferences()
        var recorder = Recorder()
        for (second, source) in [(0,editor),(5,editor),(7,doc),(12,doc),(17,chat),(20,nil)] as [(Int,Source?)] {
            if let saved = recorder.sample(source, at: at(second), idle: 0, prefs: prefs) { try db.save(saved) }
        }
        let rows = try db.sessions(in: range)
        #expect(rows.map(\.source) == [editor,doc,chat])
        #expect(rows.map(\.duration) == [7,10,3])
        #expect(report(rows).categories == [.building: 17, .communication: 3])
        #expect(report(rows).total == 20)
        #expect(recorder.current == nil)
    }

    @Test func idleSleepPauseLockAndWake() throws {
        var r = Recorder()
        var p = Preferences()
        _ = r.sample(editor, at: at(0), idle: 298, prefs: p)
        let end = r.sample(editor, at: at(5), idle: 303, prefs: p)
        #expect(end?.end == at(2))
        #expect(r.current == nil)
        _ = r.sample(editor, at: at(10), idle: 0, prefs: p)
        let beforeSleep = r.sample(nil, at: at(12), idle: 0, prefs: p)
        #expect(beforeSleep?.duration == 2)
        _ = r.sample(editor, at: at(400), idle: 0, prefs: p)
        #expect(r.current?.start == at(400))
        #expect(r.sample(editor, at: at(900), idle: 0, prefs: p) == nil)
        #expect(r.current?.start == at(900))
        p.paused = true
        #expect(r.sample(doc, at: at(902), idle: 0, prefs: p)?.duration == 2)
        #expect(r.current == nil)
        _ = r.sample(chat, at: at(907), idle: 0, prefs: p)
        #expect(r.current == nil)
    }

    @Test func exclusionsAndChromePrivacy() throws {
        var p = Preferences()
        p.excludedDomains = ["apple.com"]
        p.excludedApps = ["Slack"]
        #expect(p.excludes(doc))
        #expect(p.excludes(chat))
        #expect(!p.excludes(.web(url: "https://notapple.com", title: "test", saveTitle: true)))
        var r = Recorder()
        _ = r.sample(doc, at: at(0), idle: 0, prefs: p)
        #expect(r.current == nil)
        #expect(ChromeResult.decode(["incognito","https://private.example","private"], saveTitle: true) == .hidden)
        #expect(ChromeResult.decode(["skip"], saveTitle: true) == .hidden)
        #expect(ChromeResult.decode(["normal", "https://a.org"], saveTitle: true) == .hidden)
        let source = Source.web(url: "https://www.Example.com/foo?token=secret#ref", title: "hello", saveTitle: true)
        #expect(source.domain == "example.com")
        let data = String(decoding: try JSONEncoder().encode(source), as: UTF8.self)
        #expect(!data.contains("secret"))
        #expect(!data.contains("/foo"))
        #expect(Source.web(url: "https://example.com/foo", title: "https://example.com/foo#secret", saveTitle: true).title == nil)
        #expect(Source.web(url: "chrome://settings", title: "Private", saveTitle: true).title == nil)
        #expect(Source.web(url: "https://example.com", title: "Do not save", saveTitle: false).title == nil)
    }

    @MainActor @Test func chromeScriptCompilesWithoutReadingTabs() throws {
        let script = try #require(NSAppleScript(source: ChromeReader.scriptText))
        var error: NSDictionary?
        let ok = script.compileAndReturnError(&error)
        #expect(ok, "AppleScript error \(String(describing: error))")
    }

    @Test func privateWindowsAndStaleChromeReads() {
        let samples = ["normal","100","200","100","200","https://developer.apple.com/","Swift"]
        #expect(ChromeResult.decode(samples, saveTitle: true) == .normal(doc))
        var changed = samples
        changed[3] = "101"
        #expect(ChromeResult.decode(changed, saveTitle: true) == .hidden)
        changed = samples
        changed[4] = "201"
        #expect(ChromeResult.decode(changed, saveTitle: true) == .hidden)
        changed = samples
        changed[0] = "incognito"
        #expect(ChromeResult.decode(changed, saveTitle: true) == .hidden)
        #expect(ChromeResult.failure(-1743) == .denied)
        #expect(ChromeResult.failure(-1712) == .unavailable)
    }
}

@Suite struct ReportTests {
    @Test func sustainedWorkWithoutAStartIsOnlyActivity() {
        let result = report([item(0,600), item(600,900,doc), item(900,960,chat), item(960,1260)])
        #expect(result.total == 1260)
        #expect(result.focused == 0)
        #expect(result.days[0].hourly[0] == 0)
        #expect(result.blocks.isEmpty)
        #expect(result.focusedIDs.isEmpty)
        #expect(result.categories[.building] == 1200)
        #expect(result.categories[.communication] == 60)
    }

    @Test func aGapCountsNoTimeWithinTheSameManualSession() {
        let id = UUID()
        let result = report([item(0,900, focusID: id), item(920,1500,chat, focusID: id), item(1500,3000)])
        #expect(result.blocks.map(\.duration) == [1480])
        #expect(result.focused == 1480)
        #expect(result.total == 2980)
        #expect(result.days[0].hourly[0] == 1480)
    }

    @Test func midnightAndWeekBoundary() {
        let crossing = report([item(-1800,1200, focusID: UUID()), item(85800,87600, focusID: UUID())])
        #expect(crossing.total == 3000)
        #expect(crossing.focused == 3000)
        #expect(crossing.days[0].total == 1800)
        #expect(crossing.days[1].total == 1200)
        #expect(crossing.days[0].hourly[23] == 600)
        #expect(crossing.days[1].hourly[0] == 1200)
        let next = Session(start: range.end.addingTimeInterval(-2400), end: range.end.addingTimeInterval(600),
                           source: doc, focusID: UUID())
        #expect(report([next]).total == 2400)
        #expect(report([next]).focused == 2400)
        #expect(Report([next], range: Week.range(range.end), prefs: Preferences()).focused == 600)
        #expect(next.clipped(to: Week.range(range.end))?.duration == 600)
    }

    @Test func dailyBreakdownsMatchTimelineAcrossMidnight() throws {
        let midnight = Week.dates(starting: range.start)[1]
        let session = Session(start: midnight.addingTimeInterval(-900), end: midnight.addingTimeInterval(600),
                              source: doc, edits: Labels(category: .learning), focusID: UUID())
        let result = report([session])
        let groups = result.entries.groupedByDay()
        #expect(result.entries.count == 1)
        #expect(result.sources == ["developer.apple.com": 1500])
        #expect(result.focused == 1500)
        #expect(groups.count == 2)
        for (day, seconds) in zip(result.days, [900.0, 600.0]) {
            let part = try #require(groups[day.date]?.first)
            #expect(part.id == session.id)
            #expect(part.category == .learning)
            #expect(part.duration == seconds)
            #expect(day.sources[part.source.name] == seconds)
            #expect(day.categories[part.category] == seconds)
            #expect(day.total == seconds)
        }
        #expect(groups[midnight]?.first?.session.start == midnight)
    }

    @Test func daylightSaving() throws {
        let zone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        let cal = Week.calendar(zone)
        for (month, day, hours) in [(3,8,23),(11,1,25)] {
            let date = try #require(cal.date(from: DateComponents(year: 2026, month: month, day: day)))
            let next = try #require(cal.date(byAdding: .day, value: 1, to: date))
            let span = Session(start: date, end: next, source: editor, focusID: UUID())
            let output = Report([span], range: Week.range(date, calendar: cal), prefs: Preferences(), calendar: cal)
            #expect(output.days[6].focused == Double(hours * 3600))
            #expect(output.days[6].total == output.days[6].focused)
            #expect(output.days[6].sources[editor.name] == span.duration)
            #expect(output.entries.groupedByDay(calendar: cal)[date]?.first?.duration == span.duration)
        }
    }

    @Test func classificationAndIndependentOverrides() {
        let video = Source.web(url: "https://youtube.com/watch?v=123", title: "A Swift Tutorial", saveTitle: true)
        var s = item(0,1200,video)
        var p = Preferences()
        #expect(s.labels(p).category == .learning)
        p.rules = [Rule(field: .domain, pattern: "youtube.com", labels: Labels(category: .entertainment)),
                   Rule(field: .title, pattern: "swift", labels: Labels(focus: true))]
        #expect(s.labels(p) == Labels(category: .entertainment, focus: false))
        #expect(report([s], prefs:p).focused == 0)
        s.archived = Labels(focus: true)
        s.edits = Labels(focus: true)
        #expect(report([s], prefs:p).focused == 0)
        s.focusID = UUID()
        #expect(s.labels(p) == Labels(category: .entertainment, focus: true))
        #expect(report([s], prefs:p).focused == 1200)
        s.edits = Labels(focus: false)
        #expect(s.labels(p) == Labels(category: .entertainment, focus: false))
        #expect(report([s], prefs:p).focused == 0)
        #expect(!Classifier.needsPrediction(s, p))
    }
}

@Suite struct PersistenceTests {
    @Test func reopenAndDelete() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let path = folder.appending(path: "data.sqlite3").path
        var p = Preferences()
        p.appearance = .dark
        p.paused = true
        p.excludedApps = ["Slack"]
        let row = item(50,60)
        do {
            let db = try Database(path: path)
            try db.save(row)
            try db.save(p)
        }
        let db = try Database(path: path)
        #expect(try db.preferences() == p)
        #expect(try db.session(row.id) == row)
        #expect(throws: StorageError.self) { try db.save(item(59,62)) }
        try db.save(item(60,90))
        try db.delete(row.id)
        #expect(try db.sessions(in: range).count == 1)
        try db.clearHistory()
        #expect(try db.sessions(in: range).isEmpty)
        #expect(try db.preferences() == p)
        p.appearance = nil
        try db.save(p)
        #expect(try db.preferences().appearance == nil)
    }

    @Test func titleExpiryPreservesCategoryAndDuration() throws {
        let db = try Database()
        let source = Source.web(url:"https://youtube.com/lesson", title:"Swift lecture", saveTitle:true)
        let old = item(0,1000,source)
        let recent = item(1000,2000,source)
        try db.save(old)
        try db.save(recent)
        let prefs = Preferences()
        try db.expireTitles(before: at(1000), prefs: prefs)
        let saved = try #require(try db.session(old.id))
        #expect(saved.source.title == nil)
        #expect(saved.source.domain == "youtube.com")
        #expect(saved.labels(prefs).category == .learning)
        #expect(try db.session(recent.id)?.source.title == "Swift lecture")
        #expect(report(try db.sessions(in:range)).total == 2000)
    }

    @Test func sampleWeekReconciles() throws {
        let db = try Database()
        try SampleWeek.seed(db, week: range.start)
        let r = report(try db.sessions(in: range))
        #expect(r.entries.count == 89)
        #expect(r.total == 35*3600+42*60)
        #expect(r.blocks.count == 13)
        #expect(r.focused == 15*3600+45*60)
        #expect(r.entries.filter { $0.session.focusID != nil }.reduce(0) { $0 + $1.duration } == r.focused)
        #expect(r.days.map(\.focused).reduce(0,+) == r.focused)
        #expect(r.entries.allSatisfy { $0.session.edits == Labels() && $0.session.archived == Labels() })
        #expect(r.categories.values.reduce(0,+) == r.total)
        #expect(r.sources.values.reduce(0,+) == r.total)
        for (source, total) in r.sources {
            #expect(r.days.reduce(0) { $0 + $1.sources[source, default: 0] } == total)
        }
    }

    @MainActor @Test func sampleRuleAndManualOverride() throws {
        let model = Model(demo: true)
        let focused = model.report.focused
        let row = try #require(model.report.entries.first { $0.source.domain == "substack.com" && $0.focus }?.session)
        let rule = Rule(field: .domain, pattern: "substack.com", labels: Labels(category: .social))
        #expect(model.saveRule(rule))
        #expect(row.labels(model.prefs).category == .social)
        #expect(model.report.focused == focused)
        #expect(model.edit(row.id, edits: Labels(category: .creating)))
        #expect(model.sessions.first { $0.id == row.id }?.labels(model.prefs).category == .creating)
        #expect(model.report.focused == focused)
    }
}

@Suite struct ReviewTests {
    @Test func timeAxisCoversFreshAndFullWeeks() {
        #expect(TimeAxis(peak: 16).maximum == 20)
        let short = TimeAxis(peak: 90)
        #expect((0...4).map(short.tick) == ["0", "30s", "60s", "90s", "120s"])
        #expect(TimeAxis(peak: 121).step == 60)
        #expect(TimeAxis(peak: 7 * 3600).maximum == 8 * 3600)
        #expect(TimeAxis(peak: 25 * 3600).maximum >= 25 * 3600)
    }

    @Test func heatmapDrillDownOnClockChanges() throws {
        let cal = Week.calendar(try #require(TimeZone(identifier: "America/Los_Angeles")))
        let spring = try #require(cal.date(from: DateComponents(year: 2026, month: 3, day: 8)))
        let fall = try #require(cal.date(from: DateComponents(year: 2026, month: 11, day: 1)))
        #expect(Week.hourRange(2, on: spring, calendar: cal) == nil)
        #expect(Week.hourRange(1, on: fall, calendar: cal)?.duration == 7200)
        for (day, hours) in [(spring, 23), (fall, 25)] {
            let intervals = (0..<24).compactMap { Week.hourRange($0, on: day, calendar: cal) }
            #expect(intervals.reduce(0) { $0 + $1.duration } == Double(hours * 3600))
            #expect(zip(intervals, intervals.dropFirst()).allSatisfy { $0.end == $1.start })
        }
    }

    @MainActor @Test func comparisonOnlyWhenBothWeeksHaveTime() throws {
        let model = Model(demo: true)
        let sample = model.week
        #expect(model.canCompare)
        model.select(Week.shift(sample, -1))
        #expect(!model.canCompare)
        model.select(.now)
        #expect(!model.canCompare)
        model.clear()
        let boundary = model.week
        try model.add(Session(start: boundary.addingTimeInterval(-120),
                              end: min(.now, boundary.addingTimeInterval(60)), source: editor))
        model.select(boundary)
        #expect(model.canCompare)
        #expect(model.previous.sources[editor.name] == 120)
    }

    @MainActor @Test func focusAndSourceDrillDown() throws {
        let model = Model(demo: true)
        let nav = Navigation()
        let day = try #require(model.report.days.first)
        let hour = try #require(Week.hourRange(9, on: day.date))
        nav.open(.timeline, day: day.date, slice: hour)
        let slice = nav.matches(in: model)
        #expect(slice.reduce(0) { $0 + ($1.focus ? $1.duration : 0) } == day.hourly[9])
        #expect(slice.allSatisfy { $0.session.start >= hour.start && $0.session.end <= hour.end })
        let block = try #require(model.report.blocks.first)
        nav.open(.timeline, slice: DateInterval(start: block.start, end: block.end))
        let sessions = nav.matches(in: model)
        #expect(sessions.reduce(0) { $0 + ($1.focus ? $1.duration : 0) } == block.duration)
        #expect(sessions.contains { $0.source.name == "Slack" && $0.focus })
        nav.changeWeek(to: Week.shift(model.week, -1), model: model)
        #expect(nav.slice == nil && nav.day == nil)
        #expect(nav.matches(in: model).count == model.report.entries.count)
        nav.open(.timeline, source: "Google Chrome")
        #expect(nav.matches(in: model).isEmpty)
        nav.open(.timeline)
        nav.query = "Google Chrome"
        #expect(!nav.matches(in: model).isEmpty)
        nav.open(.timeline, source: "github.com")
        #expect(nav.matches(in: model).allSatisfy { $0.source.name == "github.com" })
    }
}
