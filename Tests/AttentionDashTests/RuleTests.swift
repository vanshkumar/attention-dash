import Foundation
import Testing
@testable import AttentionDash

@Suite struct RulePreviewTests {
    private let week = Week.range(Date(timeIntervalSinceReferenceDate: 800_000_000))
    private let site = Source(bundle: Source.chrome, app: "Google Chrome", domain: "read.example.org", title: "An essay")

    @Test func countsEachMatchOnceAndOnlyInSelectedWeek() {
        let start = week.start
        let before = Session(start: start.addingTimeInterval(-300), end: start, source: site)
        let overnight = Session(start: start.addingTimeInterval(-30), end: start.addingTimeInterval(90), source: site)
        let edited = Session(start: week.end.addingTimeInterval(-60), end: week.end.addingTimeInterval(30),
                             source: site, edits: Labels(category: .planning))
        let rule = Rule(field: .domain, pattern: "example.org", labels: Labels(category: .learning))
        let preview = RulePreview(rule, sessions: [before, overnight, edited], range: week, prefs: Preferences())
        #expect(preview.matches == 2)
        #expect(preview.seconds == 150)
        #expect(preview.changes == 1)
    }

    @Test func editingAccountsForFormerMatchesAndPriority() {
        let a = Session(start: week.start, end: week.start.addingTimeInterval(60), source: site)
        var b = Session(start: a.end, end: a.end.addingTimeInterval(60), source: site)
        b.source.title = "Other"
        var rule = Rule(field: .domain, pattern: "example.org", labels: Labels(category: .learning))
        var prefs = Preferences()
        prefs.upsertRule(rule)
        prefs.upsertRule(Rule(field: .title, pattern: "essay", labels: Labels(category: .creating)))
        rule.field = .title
        rule.pattern = "essay"
        let preview = RulePreview(rule, sessions: [a, b], range: week, prefs: prefs)
        #expect(preview.matches == 1)
        #expect(preview.changes == 2)
        prefs.upsertRule(rule)
        #expect(prefs.rules.count == 2)
        #expect(a.labels(prefs).category == .learning)
        #expect(b.labels(prefs).category == .other)
    }

    @Test func legacyRuleAloneDoesNotChangeClassification() {
        let item = Session(start: week.start, end: week.start.addingTimeInterval(1200), source: site)
        let old = Rule(field: .domain, pattern: "example.org", labels: Labels(intention: "Intentional"))
        var prefs = Preferences()
        let preview = RulePreview(old, sessions: [item], range: week, prefs: prefs)
        #expect(preview.changes == 0)
        prefs.upsertRule(old)
        #expect(item.labels(prefs) == item.labels(Preferences()))
        #expect(Report([item], range: week, prefs: prefs).focused == 0)
    }

    @Test func legacyFocusRulesAreInactiveUntilGivenACategory() {
        let ordinary = Session(start: week.start, end: week.start.addingTimeInterval(1800), source: site)
        let manual = Session(start: ordinary.end, end: ordinary.end.addingTimeInterval(90),
                             source: site, focusID: UUID())
        let visits = [ordinary, manual]
        for flag in [true, false] {
            var rule = Rule(field: .domain, pattern: "example.org", labels: Labels(focus: flag))
            var prefs = Preferences()
            #expect(!rule.labels.hasOverride)
            #expect(RulePreview(rule, sessions: visits, range: week, prefs: prefs).changes == 0)
            prefs.upsertRule(rule)
            #expect(Report(visits, range: week, prefs: prefs).focused == 90)

            rule.labels.category = .learning
            #expect(rule.labels.hasOverride)
            #expect(RulePreview(rule, sessions: visits, range: week, prefs: prefs).changes == 2)
            prefs.upsertRule(rule)
            let report = Report(visits, range: week, prefs: prefs)
            #expect(report.categories == [.learning: 1890])
            #expect(report.focused == 90)
        }
    }
}
