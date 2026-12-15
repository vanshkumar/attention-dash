import Foundation
import Testing
@testable import AttentionDash

@Suite struct ManualFocusTests {
    private let week = Week.range(Date(timeIntervalSinceReferenceDate: 800_000_000))
    private let calendar = Source(bundle: "com.apple.iCal", app: "Calendar")
    private let notes = Source(bundle: "md.obsidian", app: "Obsidian")
    private let site = Source.web(url: "https://personal.example", title: "Year in review", saveTitle: true)

    private func at(_ seconds: Double) -> Date { week.start.addingTimeInterval(seconds) }

    @Test func oldFocusPreferencesDoNotAffectReports() throws {
        let data = Data("""
            {"paused":false,"idleMinutes":8,"focusMinutes":1,"detourSeconds":120,
             "retentionDays":7,"modelEnabled":false,"focusCategories":["Planning & admin"],
             "rules":[],"excludedApps":["Mail"],"excludedDomains":[]}
            """.utf8)
        let prefs = try JSONDecoder().decode(Preferences.self, from: data)
        #expect(prefs.appearance == nil)
        #expect(prefs.idleMinutes == 8 && prefs.retentionDays == 7)
        #expect(prefs.excludedApps == ["Mail"])
        let report = Report([Session(start: at(0), end: at(1800), source: calendar),
                             Session(start: at(1800), end: at(1830), source: site, focusID: UUID())],
                            range: week, prefs: prefs)
        #expect(report.total == 1830)
        #expect(report.focused == 30)
    }

    @Test func togglingInTheSameAppSplitsOnlyAtTheTwoBoundaries() throws {
        let id = UUID(), prefs = Preferences()
        let db = try Database()
        var recorder = Recorder()
        let samples: [(Double, UUID?)] = [(0, nil), (4, id), (9, id), (12, nil), (15, nil)]
        for (time, focusID) in samples {
            if let row = recorder.sample(calendar, at: at(time), idle: 0, prefs: prefs, focusID: focusID) {
                try db.save(row)
            }
        }
        let rows = try db.sessions(in: week)
        #expect(rows.map(\.focusID) == [nil, id, nil])
        #expect(rows.map(\.duration) == [4, 8, 3])
        let report = Report(rows, range: week, prefs: prefs)
        #expect(report.focused == 8)
        #expect(report.blocks.first?.id == id)
        #expect(report.blocks.first?.interval == DateInterval(start: at(4), end: at(12)))
    }

    @Test func annualReviewCountsOnceAcrossAppsWithoutChangingCategories() {
        let id = UUID()
        let rows = [
            Session(start: at(0), end: at(480), source: calendar, focusID: id),
            Session(start: at(480), end: at(1200), source: notes, focusID: id),
            Session(start: at(1200), end: at(1800), source: site, focusID: id)
        ]
        let rule = Rule(field: .app, pattern: "Obsidian", labels: Labels(focus: false))
        for prefs in [Preferences(), Preferences(rules: [rule])] {
            let report = Report(rows, range: week, prefs: prefs)
            #expect(report.categories == [.planning: 480, .creating: 720, .other: 600])
            #expect(report.blocks.map(\.duration) == [1800])
            #expect(report.focusedIDs == Set(rows.map(\.id)))
            #expect(report.focused == report.total)
        }
    }

    @Test func adjacentStartsStayDistinctAndSurroundingWorkDoesNotCount() {
        let report = Report([
            Session(start: at(0), end: at(1200), source: notes),
            Session(start: at(1200), end: at(1210), source: notes, focusID: UUID()),
            Session(start: at(1210), end: at(1230), source: notes, focusID: UUID()),
            Session(start: at(1230), end: at(2430), source: notes)
        ], range: week, prefs: Preferences())
        #expect(report.blocks.map(\.duration) == [10, 20])
        #expect(report.total == 2430)
        #expect(report.focused == 30)
        #expect(report.markdown.contains("- 40m recorded · 30s focused"))
        #expect(report.days.map(\.focused).reduce(0, +) == report.focused)
    }

    @MainActor @Test func sessionCorrectionKeepsTheRestOfTheManualBlock() throws {
        let model = Model(demo: true)
        #expect(!model.toggleFocus())
        #expect(model.clear())
        let id = UUID()
        let visit = Session(start: at(300), end: at(480), source: site, focusID: id)
        try model.add(Session(start: at(0), end: at(300), source: notes, focusID: id))
        try model.add(visit)
        try model.add(Session(start: at(480), end: at(600), source: calendar, focusID: id))
        #expect(model.edit(visit.id, edits: Labels(focus: false)))
        #expect(model.configure { $0.retentionDays = 0 })
        model.select(week.start)
        #expect(model.report.blocks.map(\.duration) == [420])
        #expect(model.report.blocks.first?.id == id)
        #expect(!model.report.focusedIDs.contains(visit.id))
        #expect(model.report.total == 600)
        #expect(model.edit(visit.id, edits: Labels()))
        #expect(model.report.focused == 600)
        #expect(model.report.markdown.contains("- 10m recorded · 10m focused"))
        #expect(!model.report.markdown.contains("personal.example"))
    }

    @Test func excludingTheOnlyVisitRemovesTheBlockWithoutLosingActivity() {
        let excluded = Session(start: at(0), end: at(1500), source: notes,
                               edits: Labels(focus: false), focusID: UUID())
        let report = Report([excluded], range: week, prefs: Preferences())
        #expect(report.total == 1500)
        #expect(report.blocks.isEmpty)
        #expect(report.focused == 0)
        #expect(report.days[0].focused == 0)
    }

    @Test func missingTimeDoesNotSplitOrExtendManualFocus() {
        let id = UUID()
        let visits = [
            Session(start: at(-60), end: at(120), source: calendar, focusID: id),
            Session(start: at(3600), end: at(3660), source: site, focusID: id)
        ]
        let prior = Report(visits, range: Week.range(at(-1)), prefs: Preferences())
        #expect(prior.focused == 60)
        #expect(prior.blocks.first?.interval == DateInterval(start: at(-60), end: at(0)))
        let report = Report(visits, range: week, prefs: Preferences())
        #expect(report.blocks.first?.id == prior.blocks.first?.id)
        #expect(report.blocks.map(\.duration) == [180])
        #expect(report.blocks.first?.interval == DateInterval(start: at(0), end: at(3660)))
        #expect(report.focused == 180)
        #expect(report.days[0].hourly[0] == 120)
        #expect(report.days[0].hourly[1] == 60)
        #expect(report.focused == report.total)
    }
}
