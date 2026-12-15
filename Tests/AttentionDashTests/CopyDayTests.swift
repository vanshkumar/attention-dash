import AppKit
import Testing
@testable import AttentionDash

@Suite @MainActor struct CopyDayTests {
    @Test func dailyClipboardUsesOnlyTheSelectedDaysTotalsAndTopCategories() throws {
        let model = Model(demo: true)
        model.clear()
        let midnight = Week.dates(starting: model.week)[1]
        let reader = Source(bundle: Source.chrome, app: "Chrome", domain: "private.example", title: "Lecture notes")
        try model.add(Session(start: midnight.addingTimeInterval(-900), end: midnight.addingTimeInterval(600),
                              source: reader, note: "Private thought", focusID: UUID()))
        var start = midnight.addingTimeInterval(600)
        for (app, minutes) in [("Mail", 5), ("Xcode", 3), ("Custom task", 2)] {
            let end = start.addingTimeInterval(Double(minutes * 60))
            try model.add(Session(start: start, end: end, source: Source(bundle: "test", app: app)))
            start = end
        }

        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let days = model.report.days
        #expect(CopyDay.copy(model, day: days[1], to: board))
        let date = midnight.formatted(.dateTime.weekday(.wide).month(.abbreviated).day().year())
        #expect(board.string(forType: .string) == """
            *Sample week*

            **\(date) · Mac activity**
            - 20m recorded · 10m focused
            - Reading & learning 10m · Communication 5m · Building & coding 3m
            """)
        #expect(days[0].markdown.contains("15m recorded · 15m focused"))
    }
}
