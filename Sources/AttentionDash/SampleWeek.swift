import Foundation

/// Generated only inside the isolated, in-memory preview.
enum SampleWeek {
    static func seed(_ db: Database, week: Date) throws {
        let cal = Week.calendar()
        let samples: [Source] = [
            .init(bundle: "com.apple.dt.Xcode", app: "Xcode"),
            .init(bundle: Source.chrome, app: "Google Chrome", domain: "github.com", title: "Review pull requests · GitHub"),
            .init(bundle: "com.tinyspeck.slackmacgap", app: "Slack"),
            .init(bundle: Source.chrome, app: "Google Chrome", domain: "youtube.com", title: "A lecture on how children learn"),
            .init(bundle: "md.obsidian", app: "Obsidian"),
            .init(bundle: Source.chrome, app: "Google Chrome", domain: "reddit.com", title: "Home · Reddit"),
            .init(bundle: "com.apple.mail", app: "Mail"),
            .init(bundle: "com.apple.iCal", app: "Calendar"),
            .init(bundle: Source.chrome, app: "Google Chrome", domain: "netflix.com", title: "A year on the tennis tour"),
            .init(bundle: Source.chrome, app: "Google Chrome", domain: "substack.com", title: "On paying attention")
        ]
        for i in -7..<7 {
            let day = cal.date(byAdding: .day, value: i, to: week)!
            let index = (i + 7) % 7
            let minutes = [37, 62, 45, 30, 50, 22, 12][index] + (i < 0 ? 7 : 0)
            // Each ID represents one press of Start focus in the sample week.
            let development = UUID(), writing = UUID()
            let eveningReading = [1, 3, 6].contains(index) ? UUID() : nil
            let plan: [(source: Int, minutes: Int, focusID: UUID?)] = [
                (7, 12, nil), (0, minutes, development), (1, 18, development),
                (2, 1, development), (0, minutes, development), (2, 19, nil),
                (3, 29, nil), (5, 12, nil), (6, 23, nil), (4, minutes, writing),
                (1, 23, writing), (2, 24, nil), (9, 21, eveningReading), (5, 16, nil), (8, 36, nil)
            ]
            var start = cal.date(bySettingHour: index > 4 ? 11 : 8 + abs(i) % 2, minute: 15, second: 0, of: day)!
            for (n, visit) in plan.enumerated() {
                if n == 8 { start.addTimeInterval(3600) }
                if n == 12 && eveningReading != nil {
                    start = cal.date(bySettingHour: 19, minute: 10, second: 0, of: day)!
                }
                if index > 4 && [1,2,3,4,5,8,9,10].contains(n) { continue }
                let end = start.addingTimeInterval(Double(visit.minutes * 60))
                try db.save(Session(start: start, end: end, source: samples[visit.source], focusID: visit.focusID))
                start = end
            }
        }
    }
}
