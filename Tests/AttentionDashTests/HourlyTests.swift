import Foundation
import Testing
@testable import AttentionDash

@Suite struct HourlyTests {
    let editor = Source(bundle: "editor", app: "Obsidian")

    @Test func hoursKeepShortVisitsAndExcludeOnlyFromFocus() throws {
        let range = Week.range(Date(timeIntervalSinceReferenceDate: 800_000_000))
        let start = try #require(Week.hourRange(10, on: range.start)?.start)
        let site = Source(bundle: Source.chrome, app: "Chrome", domain: "example.com")
        let block = UUID()
        let sessions = [
            Session(start: start.addingTimeInterval(-30), end: start.addingTimeInterval(60),
                    source: editor, focusID: block),
            Session(start: start.addingTimeInterval(60), end: start.addingTimeInterval(60.5),
                    source: site, edits: Labels(category: .learning, focus: false), focusID: block),
            Session(start: start.addingTimeInterval(300), end: start.addingTimeInterval(360),
                    source: editor, focusID: block),
            Session(start: start.addingTimeInterval(360), end: start.addingTimeInterval(400), source: editor)
        ]
        let day = Report(sessions, range: range, prefs: Preferences()).days[0]
        #expect(day.hours.count == 24)
        #expect(day.hours[9].total == 30)
        #expect(day.hours[9].focused == 30)
        let ten = day.hours[10]
        #expect(ten.total == 160.5)
        #expect(ten.focused == 120)
        #expect(ten.sources == ["Obsidian": 160, "example.com": 0.5])
        #expect(ten.categories == [.creating: 160, .learning: 0.5])
        #expect(day.total == 190.5)
        #expect(day.focused == 150)
    }

    @Test func hourlyTotalsMatchTheLocalDayAndHourDrillDowns() throws {
        let cal = Week.calendar(try #require(TimeZone(identifier: "America/Los_Angeles")))
        for (month, day) in [(3, 8), (11, 1)] {
            let date = try #require(cal.date(from: DateComponents(year: 2026, month: month, day: day)))
            let range = Week.range(date, calendar: cal)
            let overnight = Session(start: date.addingTimeInterval(-120), end: range.end, source: editor)
            let report = Report([overnight], range: range, prefs: Preferences(), calendar: cal)
            #expect(report.days[5].hours[23].total == 120)
            let sunday = report.days[6]
            #expect(sunday.hours.reduce(0) { $0 + $1.total } == sunday.total)
            #expect(sunday.focused == 0)
            for (index, hour) in sunday.hours.enumerated() {
                let seconds = Week.hourRange(index, on: date, calendar: cal)?.duration ?? 0
                #expect(hour.total == seconds)
                #expect(hour.sources[editor.name, default: 0] == seconds)
                #expect(hour.categories[.creating, default: 0] == seconds)
            }
        }
    }
}
