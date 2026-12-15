import SwiftUI

struct Overview: View {
    let report: Report
    let previous: Report?
    let nav: Navigation

    var body: some View {
        GeometryReader { size in
            let roomy = size.size.height >= 570
            ScrollView {
                VStack(spacing: roomy ? 24 : 14) {
                    summary
                    if let block = report.blocks.last {
                        recent("Last focus block", interval: block.interval, context: block.context, seconds: block.duration)
                    } else if let visit = report.recentActivity {
                        recent("Recent activity", interval: DateInterval(start: visit.session.start, end: visit.session.end),
                               context: visit.source.name, seconds: visit.duration)
                    }
                    WeeklyChart(report: report, previous: previous, nav: nav, height: roomy ? 340 : 256)
                }.padding(.bottom, 24)
            }
        }
    }

    private var summary: some View {
        HStack(spacing: 36) {
            let days = report.days.filter { $0.total > 0 }.count
            Metric(label: "Active time", value: duration(report.total),
                   hint: previous.map { "Prior week · \(duration($0.total))" }
                        ?? (days > 1 ? "\(duration(report.total / Double(days))) per active day" : "1 active day")) {
                nav.showSessions()
            }.help("Show all sessions")
            let count = report.blocks.count
            Metric(label: "Focus time", value: duration(report.focused),
                   hint: previous.map { "Prior week · \(duration($0.focused))" }
                        ?? (count == 0 ? "No focus blocks this week" : "\(count) focus \(count == 1 ? "block" : "blocks")"),
                   tint: .teal) {
                nav.open(.focus)
            }.help("Show focus blocks and hourly activity")
        }
    }

    private func recent(_ label: String, interval: DateInterval, context: String, seconds: Double) -> some View {
        Button { nav.open(.timeline, slice: interval) } label: {
            HStack(spacing: 12) {
                Image(systemName: "clock.arrow.circlepath").foregroundStyle(Color.accent)
                Text(label).fontWeight(.semibold)
                Text(interval.start, format: .dateTime.weekday(.abbreviated).hour().minute())
                    .foregroundStyle(Color.muted)
                Text(context).lineLimit(1).allWidth()
                Text(duration(seconds)).foregroundStyle(Color.teal)
                Image(systemName: "arrow.right").font(.callout).foregroundStyle(Color.accent)
            }.padding(.horizontal, 12).frame(height: 42)
                .background(Color.quiet, in: RoundedRectangle(cornerRadius: 8))
        }.buttonStyle(PlainAction()).help("Show this time in Timeline")
    }
}
