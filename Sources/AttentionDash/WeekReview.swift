import SwiftUI

enum DayPeriod: String, CaseIterable, Identifiable {
    case morning = "Before noon", afternoon = "Noon to 5 pm", evening = "After 5 pm"
    var id: Self { self }
    var hours: Range<Int> {
        switch self {
        case .morning: 0..<12
        case .afternoon: 12..<17
        case .evening: 17..<24
        }
    }

    func interval(on day: Date, calendar cal: Calendar = Week.calendar()) -> DateInterval {
        let date = cal.dateInterval(of: .day, for: day)!
        func boundary(_ hour: Int) -> Date {
            if hour == 0 { return date.start }
            if hour == 24 { return date.end }
            return cal.date(bySettingHour: hour, minute: 0, second: 0, of: day)!
        }
        return DateInterval(start: boundary(hours.lowerBound), end: boundary(hours.upperBound))
    }
}

extension Report {
    func focusTime(in period: DayPeriod) -> Double {
        days.reduce(0) { $0 + $1.hourly[period.hours].reduce(0, +) }
    }

    var markdown: String {
        let week = (range.start..<range.end.addingTimeInterval(-1)).formatted(.interval.month(.abbreviated).day().year())
        return activityMarkdown(week, total: total, focused: focused, categories: categories)
    }
}

extension Day {
    var markdown: String {
        let day = date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day().year())
        return activityMarkdown(day, total: total, focused: focused, categories: categories)
    }
}

// Build the clipboard text exclusively from dates, known labels and durations.
// Titles, hosts, manual activity names and free text stay out of the digest.
private func activityMarkdown(_ dates: String, total: Double, focused: Double, categories: [Category: Double]) -> String {
    let activities = categories.sorted { a, b in
        a.value == b.value ? a.key.rawValue < b.key.rawValue : a.value > b.value
    }.prefix(3).map { "\($0.key.rawValue) \(duration($0.value))" }.joined(separator: " · ")
    var lines = [
        "**\(dates) · Mac activity**",
        "- \(duration(total)) recorded · \(duration(focused)) focused"
    ]
    if !activities.isEmpty { lines.append("- " + activities) }
    return lines.joined(separator: "\n")
}

struct CopyWeek: View {
    let model: Model

    static func copy(_ model: Model, to board: NSPasteboard) -> Bool {
        CopySummary.copy(model.report.markdown, sample: model.demo, to: board)
    }

    var body: some View {
        CopySummary(model: model, period: "week") { Self.copy(model, to: $0) }
    }
}

struct CopyDay: View {
    let model: Model
    let day: Day

    static func copy(_ model: Model, day: Day, to board: NSPasteboard) -> Bool {
        CopySummary.copy(day.markdown, sample: model.demo, to: board)
    }

    var body: some View {
        CopySummary(model: model, period: "day") { Self.copy(model, day: day, to: $0) }.id(day.date)
    }
}

private struct CopySummary: View {
    let model: Model
    let period: String
    let write: (NSPasteboard) -> Bool
    @State private var copied = false

    static func copy(_ markdown: String, sample: Bool, to board: NSPasteboard) -> Bool {
        let text = (sample ? "*Sample week*\n\n" : "") + markdown
        board.clearContents()
        return board.setString(text, forType: .string)
    }

    var body: some View {
        Button {
            copied = write(.general)
            if !copied { model.message = "Couldn’t copy the \(period). Try again." }
        } label: {
            Label(copied ? "Copied" : "Copy \(period)", systemImage: copied ? "checkmark" : "doc.on.doc")
        }.buttonStyle(TextLink()).fixedSize()
            .help("Copy a Markdown summary of the \(period). Includes recorded time, focus and the top activities. Omits apps, sites, titles and notes.")
            .task(id: copied) {
                guard copied else { return }
                try? await Task.sleep(for: .seconds(2))
                if !Task.isCancelled { copied = false }
            }
    }
}
