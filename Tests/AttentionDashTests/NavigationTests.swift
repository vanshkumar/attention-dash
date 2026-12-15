import Foundation
import AppKit
import Testing
@testable import AttentionDash

@Suite @MainActor struct NavigationTests {
    let editor = Source(bundle: "editor", app: "Xcode")
    let journal = Source(bundle: "notes", app: "Obsidian")
    let mail = Source(bundle: "mail", app: "Mail")

    @Test func sampleClipboardUsesTheSelectedWeekOnly() {
        let model = Model(demo: true)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        #expect(CopyWeek.copy(model, to: board))
        #expect(board.string(forType: .string) == "*Sample week*\n\n" + model.report.markdown)
        #expect(board.string(forType: .string)?.contains("37h 27m") == false)
    }

    @Test func blockDrillDownShowsExcludedVisitsWithoutCountingThem() throws {
        let model = Model(demo: true)
        model.clear()
        let week = model.week
        let id = UUID()
        let items: [(Int, Int, Source, UUID?)] = [
            (0, 60, mail, nil), (60, 720, editor, id), (720, 780, mail, id),
            (780, 1440, journal, id), (1440, 2700, editor, nil)
        ]
        for (a, b, source, focusID) in items {
            try model.add(Session(start: week.addingTimeInterval(Double(a)),
                                  end: week.addingTimeInterval(Double(b)), source: source, focusID: focusID))
        }
        #expect(model.edit(model.sessions[2].id, edits: Labels(focus: false)))
        let report = model.report
        let block = try #require(report.blocks.first)
        #expect(report.blocks.count == 1)
        #expect(block.duration == 1320)
        #expect(block.interval.duration == 1380)
        #expect(Set(block.sources) == ["Xcode","Obsidian"])
        #expect(report.focusedIDs == [model.sessions[1].id, model.sessions[3].id])
        #expect(report.recentActivity == nil)
        let nav = Navigation()
        nav.open(.timeline, source: "Mail")
        #expect(nav.matches(in: model).map(\.id) == [model.sessions[0].id, model.sessions[2].id])
        nav.open(.timeline, slice: block.interval)
        let rows = nav.matches(in: model)
        #expect(rows.map(\.source) == [editor, mail, journal])
        #expect(rows.reduce(0) { $0 + $1.duration } == block.interval.duration)
        #expect(rows.filter { report.focusedIDs.contains($0.id) }.reduce(0) { $0 + $1.duration } == report.focused)
    }

    @Test func transientSwitchDoesNotDisplaceWorkUnlessAnnotated() throws {
        let model = Model(demo: true)
        model.clear()
        let start = model.week
        let prior = Session(start: start, end: start.addingTimeInterval(720), source: mail)
        let glance = Session(start: start.addingTimeInterval(730), end: start.addingTimeInterval(731), source: editor)
        try model.add(prior)
        try model.add(glance)
        #expect(model.report.recentActivity?.id == prior.id)
        #expect(model.report.entries.count == 2)
        #expect(model.report.focused == 0)
        model.edit(glance.id, edits: Labels(), note: "Look up the plot")
        #expect(model.report.recentActivity?.id == glance.id)
        #expect(model.report.focused == 0)
    }

    @Test func matchingHoursClipWithoutCountingGaps() throws {
        let model = Model(demo: true)
        model.clear()
        let day = model.week
        let noon = DayPeriod.morning.interval(on: day).end
        let evening = DayPeriod.evening.interval(on: day).start
        let first = Session(start: noon.addingTimeInterval(-900), end: noon.addingTimeInterval(600),
                            source: mail, focusID: UUID())
        let last = Session(start: evening.addingTimeInterval(-600), end: evening.addingTimeInterval(1200), source: journal)
        try model.add(first)
        try model.add(last)
        let nav = Navigation()
        let report = model.report
        let expected: [(DayPeriod, Double, Double)] = [(.morning, 900, 900), (.afternoon, 1200, 600), (.evening, 1200, 0)]
        for (period, seconds, focused) in expected {
            nav.open(.timeline, period: period)
            #expect(nav.intervals(for: model).count == 7)
            let rows = nav.matches(in: model)
            #expect(rows.reduce(0) { $0 + $1.duration } == seconds)
            #expect(rows.filter(\.focus).reduce(0) { $0 + $1.duration } == focused)
            #expect(report.focusTime(in: period) == focused)
        }
        nav.day = day
        nav.period = .afternoon
        let rows = nav.matches(in: model)
        #expect(rows.map(\.duration) == [600, 600])
        #expect(rows.first?.session.end == first.end)
        #expect(rows.last?.session.start == last.start)
        #expect(report.total == first.duration + last.duration)
        let hour = try #require(Week.hourRange(12, on: day))
        nav.open(.timeline, slice: hour)
        #expect(nav.matches(in: model).map(\.duration) == [600])
        #expect(report.days[0].hourly[12] == 600)
    }

    @Test func showDayCrossesWeeksAndClearsStaleFilters() throws {
        let model = Model(demo: true)
        let monday = model.week
        let sunday = monday.addingTimeInterval(-60)
        let nav = Navigation()
        nav.open(.timeline, category: .learning, source: "Mail", period: .morning)
        nav.query = "article"
        nav.showDay(sunday, model: model)
        nav.reconcileWeek(model.week)
        #expect(nav.day == Week.calendar().startOfDay(for: sunday))
        #expect(nav.source == nil && nav.category == nil && nav.period == nil && nav.query.isEmpty)
        #expect(!nav.matches(in: model).isEmpty)
        let block = try #require(model.report.blocks.first)
        nav.open(.timeline, slice: block.interval)
        nav.reconcileWeek(model.week)
        #expect(nav.slice == block.interval)
        nav.reconcileWeek(monday)
        #expect(nav.slice == nil)
        nav.showDay(monday, model: model)
        nav.reconcileWeek(model.week)
        #expect(nav.day == monday)
        #expect(model.week == monday)
        #expect(!nav.matches(in: model).isEmpty)
    }

    @Test func localPeriodsAndComparisonsAcrossClockChanges() throws {
        let cal = Week.calendar(try #require(TimeZone(identifier: "America/Los_Angeles")))
        for (month, day, length) in [(3, 8, 23), (11, 1, 25)] {
            let date = try #require(cal.date(from: DateComponents(year: 2026, month: month, day: day, hour: 18, minute: 7)))
            let periods = DayPeriod.allCases.map { $0.interval(on: date, calendar: cal) }
            #expect(periods.reduce(0) { $0 + $1.duration } == Double(length * 3600))
            #expect(periods[0].end == periods[1].start && periods[1].end == periods[2].start)
            let week = Week.range(date, calendar: cal)
            let comparison = Week.comparison(for: week, now: date, calendar: cal)
            #expect(comparison.start == cal.date(byAdding: .day, value: -7, to: week.start))
            #expect(cal.component(.weekday, from: comparison.end) == cal.component(.weekday, from: date))
            #expect(cal.component(.hour, from: comparison.end) == 18)
            #expect(cal.component(.minute, from: comparison.end) == 7)
            #expect(Week.comparison(for: week, now: week.end, calendar: cal).end == week.start)
            let spansCutoff = Session(start: comparison.end.addingTimeInterval(-600),
                                      end: comparison.end.addingTimeInterval(600), source: editor, focusID: UUID())
            let compare = Report([spansCutoff], range: comparison, prefs: Preferences(), calendar: cal)
            #expect(compare.total == 600)
            #expect(compare.focused == 600)
            #expect(compare.days[6].total == 600)
        }
    }
}
