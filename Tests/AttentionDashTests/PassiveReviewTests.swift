import Foundation
import SQLite3
import Testing
@testable import AttentionDash

@Suite @MainActor struct PassiveReviewTests {
    private let week = Week.range(Date(timeIntervalSinceReferenceDate: 700_000_000))

    private func visit(_ start: Int, _ end: Int, _ title: String, edits: Labels = Labels()) -> Session {
        let source = Source(bundle: Source.chrome, app: "Google Chrome", domain: "reader.example.org", title: title)
        return Session(start: week.start.addingTimeInterval(Double(start * 60)),
                       end: week.start.addingTimeInterval(Double(end * 60)), source: source, edits: edits)
    }

    @Test func readingAcrossTabsNeedsNoSetupOrLabeling() throws {
        let model = Model(demo: true)
        model.clear()
        let reading = (0..<24).map { visit($0, $0 + 1, "Lecture \($0)") }
        for item in reading { try model.add(item) }
        let report = model.report
        #expect(report.total == 1440)
        #expect(report.categories == [.learning: 1440])
        #expect(report.blocks.isEmpty)
        #expect(report.focused == 0)
        #expect(report.focusedIDs.isEmpty)
        #expect(report.days.allSatisfy { $0.focused == 0 })
        #expect(report.recentActivity?.id == reading.last?.id)
        #expect(report.markdown.contains("- 24m recorded · 0m focused"))
        let nav = Navigation()
        nav.open(.timeline, category: .learning)
        #expect(nav.matches(in: model).map(\.id) == reading.map(\.id))
        model.select(week.start)
        #expect(model.sessions == reading)
        #expect(model.prefs.rules.isEmpty)
    }

    @Test func filteringClipsTimesAndPreservesTheOriginalVisit() throws {
        let model = Model(demo: true)
        model.clear()
        let first = visit(0, 10, "Lecture 1"), last = visit(10, 25, "Lecture 2")
        try model.add(first)
        try model.add(last)
        let nav = Navigation()
        let slice = DateInterval(start: first.start.addingTimeInterval(60), end: last.end.addingTimeInterval(-120))
        nav.open(.timeline, category: .learning, slice: slice, source: "reader.example.org")
        #expect(nav.matches(in: model).map(\.duration) == [540, 780])
        nav.query = "lecture 2"
        let clipped = try #require(nav.matches(in: model).first)
        #expect(clipped.id == last.id)
        #expect(clipped.session.end == slice.end)
        #expect(model.edit(clipped.id, edits: Labels(category: .entertainment)))
        #expect(nav.matches(in: model).isEmpty)
        model.select(week.start)
        let original = try #require(model.sessions.last)
        #expect(original.start == last.start && original.end == last.end)
        #expect(model.report.categories == [.learning: 600, .entertainment: 900])
        #expect(model.report.focused == 0)
    }

    @Test func oldLabelsSurviveCorrectionsWithoutAffectingTheReport() throws {
        let model = Model(demo: true)
        model.clear()
        let old = visit(0, 25, "Lecture", edits: Labels(intention: "Distracting"))
        try model.add(old)
        #expect(model.report.focused == 0)
        #expect(model.edit(old.id, edits: Labels(category: .social)))
        model.select(week.start)
        #expect(model.sessions.first?.edits.intention == "Distracting")
        #expect(model.report.focused == 0)
        #expect(model.edit(old.id, edits: Labels()))
        model.select(week.start)
        #expect(model.sessions == [old])
        #expect(model.report.focused == 0)
    }

    @Test func historicalEligibilityCannotCreateAFocusBlock() {
        var archived = visit(0, 25, "Archived")
        archived.archived.focus = true
        let edited = visit(25, 50, "Eligible", edits: Labels(focus: true))
        let matched = visit(50, 75, "Matched")
        let rule = Rule(field: .title, pattern: "Matched", labels: Labels(category: .creating, focus: true))
        let report = Report([archived, edited, matched], range: week, prefs: Preferences(rules: [rule]))
        #expect(report.total == 4500)
        #expect(report.categories == [.other: 3000, .creating: 1500])
        #expect(report.entries.allSatisfy { !$0.focus })
        #expect(report.blocks.isEmpty)
        #expect(report.focused == 0)
    }

    @Test func sessionNoteIsSearchableAfterTitleExpiryAndCanBeCleared() throws {
        let model = Model(demo: true)
        model.clear()
        let item = visit(0, 4, "Private article")
        try model.add(item)
        #expect(model.edit(item.id, edits: Labels(), note: "  Revisit the appendix\n"))
        #expect(model.configure { $0.retentionDays = 0 })
        model.select(week.start)
        let nav = Navigation()
        nav.open(.timeline)
        nav.query = " APPENDIX "
        let match = try #require(nav.matches(in: model).first)
        #expect(match.id == item.id)
        #expect(match.source.title == nil)
        #expect(match.session.note == "Revisit the appendix")
        #expect(model.edit(item.id, edits: Labels(), note: "\n  "))
        model.select(week.start)
        #expect(nav.matches(in: model).isEmpty)
        let saved = try #require(model.sessions.first)
        #expect(saved.note == nil)
    }

    @Test func legacySQLitePayloadWithoutNoteCanBeUpdatedAndReopened() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".sqlite3")
        defer { try? FileManager.default.removeItem(at: file) }
        let id = UUID()
        do {
            let db = try Database(path: file.path)
            var connection: OpaquePointer?
            defer { sqlite3_close(connection) }
            try #require(sqlite3_open(file.path, &connection) == SQLITE_OK)
            let sql = """
                INSERT INTO sessions (id,start,end,payload,has_title)
                VALUES ('\(id.uuidString)',100,160,CAST('{"id":"\(id.uuidString)","start":100,"end":160,
                "source":{"bundle":"manual","app":"Reading"},"archived":{"intention":"Neutral"},
                "edits":{"focus":true,"intention":"Intentional"}}' AS BLOB),0)
                """
            try #require(sqlite3_exec(connection, sql, nil, nil, nil) == SQLITE_OK)
            var row = try #require(try db.session(id))
            #expect(row.note == nil)
            row.setNote("Chapter 2")
            try db.save(row)
        }
        let reopened = try Database(path: file.path)
        let row = try #require(try reopened.session(id))
        #expect(row.note == "Chapter 2")
        #expect(row.edits.focus == true)
        #expect(row.edits.intention == "Intentional")
        #expect(row.archived.intention == "Neutral")
        #expect(row.duration == 60)
        #expect(row.focusID == nil)
        #expect(row.labels(Preferences()).focus == false)
    }

    @Test func weeklyMarkdownContainsTotalsAndOmitsIdentifyingText() {
        var web = visit(0, 25, "Secret tab", edits: Labels(category: .learning, intention: "Intentional"))
        web.setNote("Private next step")
        let manual = Session(start: web.end, end: web.end.addingTimeInterval(300),
                             source: Source(bundle: "manual", app: "Custom activity"))
        let chat = Session(start: manual.end, end: manual.end.addingTimeInterval(120),
                           source: Source(bundle: "chat", app: "Slack"), focusID: UUID())
        let social = visit(1440, 1441, "Feed", edits: Labels(category: .social))
        let text = Report([web, manual, chat, social], range: week, prefs: Preferences()).markdown
        #expect(text.split(separator: "\n").count <= 3)
        #expect(text.contains("- 33m recorded · 2m focused"))
        #expect(text.contains("Reading & learning 25m"))
        #expect(text.contains("Other 5m"))
        #expect(text.contains("Communication 2m"))
        for value in ["Secret tab", "reader.example.org", "Google Chrome", "Private next step", "Custom activity",
                      "Intentional", "Unrated", "Social media", "Slack", "estimated"] {
            #expect(!text.contains(value))
        }
    }
}
