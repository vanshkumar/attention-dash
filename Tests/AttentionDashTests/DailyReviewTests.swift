import Foundation
import Testing
@testable import AttentionDash

@Suite @MainActor struct DailyReviewTests {
    @Test func defaultDayFollowsRecordedTimeButHonorsAnExplicitEmptyDay() throws {
        let model = Model(demo: true)
        model.clear()
        let dates = Week.dates(starting: model.week)
        let now = dates[3].addingTimeInterval(3600)
        #expect(model.report.reviewDay(nil, now: now).date == dates[3])
        try model.add(Session(start: dates[1].addingTimeInterval(-60), end: dates[1].addingTimeInterval(90),
                              source: Source(bundle: "editor", app: "Obsidian")))
        let report = model.report
        #expect(report.reviewDay(nil, now: now).date == dates[1])
        #expect(report.reviewDay(dates[0]).total == 60)
        #expect(report.reviewDay(dates[1]).total == 90)
        #expect(report.reviewDay(dates[2]).date == dates[2])
        #expect(report.reviewDay(dates[2]).total == 0)
        #expect(report.reviewDay(Week.shift(dates[3], -1)).date == dates[1])
    }

    @Test func selectedSiteCanSpanMoreThanOneActivity() throws {
        let model = Model(demo: true)
        model.clear()
        let midnight = Week.dates(starting: model.week)[1]
        let source = Source(bundle: Source.chrome, app: "Chrome", domain: "youtube.com")
        let reading = Source(bundle: "books", app: "Books")
        for (a, b, app, category) in [(-60, 90, source, Category.learning), (90, 120, source, .entertainment),
                                      (120, 240, reading, .learning)] {
            try model.add(Session(start: midnight.addingTimeInterval(Double(a)),
                                  end: midnight.addingTimeInterval(Double(b)), source: app,
                                  edits: Labels(category: category)))
        }
        let day = model.report.days[1]
        let site = DayBreakdown(day: day, selected: .source("youtube.com"))
        #expect(site.categories == [.learning: 90, .entertainment: 30])
        #expect(site.sources == day.sources)
        let category = DayBreakdown(day: day, selected: .category(.learning))
        #expect(category.categories == day.categories)
        #expect(category.sources == ["youtube.com": 90, "Books": 120])
        #expect(BreakdownSeries.source("youtube.com").seconds(in: day.hours[0]) == 120)
        #expect(day.focused == 0)
    }

    @Test func daySelectionsReconcileWithOptionalSessionsAndBackNavigation() throws {
        let model = Model(demo: true)
        let nav = Navigation()
        let days = model.report.days
        nav.open(.timeline)
        #expect(!nav.showingSessions)
        for day in days {
            nav.open(.timeline, day: day.date)
            #expect(!nav.showingSessions)
            for item in day.categories.keys.map(BreakdownSeries.category) + day.sources.keys.map(BreakdownSeries.source) {
                nav.showSessions(on: day.date, matching: item)
                #expect(nav.showingSessions)
                let sum = nav.matches(in: model).reduce(0) { $0 + $1.duration }
                #expect(sum == item.seconds(in: day))
                #expect(sum == day.hours.reduce(0) { $0 + item.seconds(in: $1) })
                nav.returnToDay()
                #expect(!nav.showingSessions && nav.day == day.date)
                #expect(nav.category == nil && nav.source == nil)
            }
        }
        let day = days[1]
        let interval = try #require(Week.hourRange(10, on: day.date))
        nav.showSessions(on: day.date, slice: interval)
        #expect(nav.matches(in: model).reduce(0) { $0 + $1.duration } == day.hours[10].total)
        nav.query = "Xcode"
        nav.returnToDay()
        #expect(nav.query.isEmpty && nav.slice == nil && nav.day == day.date)
        nav.showSessions()
        #expect(nav.showingSessions && nav.day == nil)
        #expect(nav.matches(in: model).count == model.report.entries.count)
        nav.open(.timeline, slice: interval)
        #expect(nav.showingSessions)
        nav.returnToDay()
        #expect(nav.day == day.date)
        nav.open(.timeline, period: .afternoon)
        #expect(nav.showingSessions)
        nav.showDay(day.date, model: model)
        #expect(!nav.showingSessions && nav.period == nil)
    }
}
