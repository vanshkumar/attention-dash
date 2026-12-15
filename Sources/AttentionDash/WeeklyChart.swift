import SwiftUI

/// Four intervals, from a few seconds on first launch up to a 25-hour Sunday.
struct TimeAxis {
    let step: Double
    var maximum: Double { step * 4 }
    func tick(_ index: Int) -> String {
        let seconds = step * Double(index)
        if seconds == 0 { return "0" }
        // The duration formatter truncates fractional minutes (e.g. 90s to 1m).
        return step < 60 ? "\(Int(seconds))s" : duration(seconds)
    }

    init(peak: Double) {
        let intervals: [Double] = [5, 10, 15, 30, 60, 120, 300, 600, 900, 1800, 3600, 7200, 10800, 14400, 18000, 21600, 25200]
        step = intervals.first { $0 * 4 >= peak } ?? ceil(peak / 4)
    }
}

struct WeeklyChart: View {
    let report: Report
    let previous: Report?
    let nav: Navigation
    let height: CGFloat
    @State private var dayIndex: Int?
    @State private var highlighted: BreakdownSeries?

    private var day: Day? { dayIndex.map { report.days[$0] } }
    private var breakdown: any TimeBreakdown {
        if let day { return day }
        return report
    }

    var body: some View {
        let limit = max(report.days.count, report.categories.count)
        HStack(alignment: .top, spacing: 36) {
            daily.frame(height: height)
            BreakdownLists(breakdown: breakdown, limit: limit,
                           rowHeight: (height - 32) / CGFloat(limit), highlighted: $highlighted,
                           hint: "Show matching sessions in Timeline") { series in
                nav.showSessions(matching: series)
            }
        }
    }

    private var daily: some View {
        let peak = report.days.map(\.total).max() ?? 0
        let scale = TimeAxis(peak: max(peak, previous?.days.map(\.total).max() ?? 0))
        return VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text("By day").heading()
                Spacer(minLength: 0)
                if let dayIndex, let day {
                    Text(day.date, format: .dateTime.weekday(.abbreviated))
                    Text(duration(day.total)).fontWeight(.medium)
                    if let previous {
                        Text("· \(duration(previous.days[dayIndex].total))").foregroundStyle(Color.rust)
                    }
                } else if let highlighted {
                    Text(highlighted.name).foregroundStyle(Color.accent).truncationMode(.middle)
                } else if previous != nil {
                    PriorMark().frame(width: 16)
                    Text("Prior week").foregroundStyle(Color.muted)
                }
            }.lineLimit(1).minimumScaleFactor(0.82).padding(.bottom, 24)
            HStack(alignment: .top, spacing: 8) {
                GeometryReader { geo in
                    ForEach(0...4, id: \.self) { n in
                        Text(scale.tick(n))
                            .font(.system(size: 11)).foregroundStyle(Color.muted)
                            .frame(width: geo.size.width, alignment: .trailing)
                            .position(x: geo.size.width/2, y: geo.size.height * Double(4-n)/4)
                    }
                }.frame(width: 28).padding(.bottom, 29).accessibilityHidden(true)
                HStack(spacing: 0) {
                    ForEach(report.days.indices, id: \.self) { i in
                        column(i, scale: scale)
                    }
                }
                .background {
                    VStack(spacing: 0) {
                        ForEach(0...4, id: \.self) { i in
                            Color.line.opacity(i == 4 ? 1 : 0.65).frame(height: 1)
                            if i != 4 { Spacer() }
                        }
                    }.padding(.bottom, 29)
                }
            }
        }.frame(minWidth: 0, maxWidth: .infinity)
    }

    private func column(_ i: Int, scale: TimeAxis) -> some View {
        let day = report.days[i]
        let prior = previous.map { highlighted?.seconds(in: $0.days[i]) ?? $0.days[i].total } ?? 0
        let selected = dayIndex == i
        let details = Category.allCases.compactMap { category in
            day.categories[category].map { "\(category.rawValue) \(duration($0))" }
        }.joined(separator: ", ")
        return Button { nav.open(.timeline, day: day.date) } label: {
            VStack(spacing: 0) {
                GeometryReader { geo in
                    let width = min(42, geo.size.width * 0.64)
                    let unit = geo.size.height / scale.maximum
                    ZStack(alignment: .bottom) {
                        RoundedRectangle(cornerRadius: 2).fill(Color.moss.opacity(0.18))
                            .frame(width: width, height: day.total * unit)
                        RoundedRectangle(cornerRadius: 2).fill(Color.moss.gradient)
                            .frame(width: width, height: (highlighted?.seconds(in: day) ?? day.total) * unit)
                        if prior > 0 {
                            PriorMark().frame(width: width + 6)
                                .offset(y: 2 - prior * unit)
                        }
                    }.frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
                }
                Text(day.date, format: .dateTime.weekday(.abbreviated))
                    .font(.system(size: 12, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Color.accent : .muted)
                    .frame(height: 29)
            }
            .background(Color.moss.opacity(selected ? 0.10 : 0), in: RoundedRectangle(cornerRadius: 3))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside { dayIndex = i } else if dayIndex == i { dayIndex = nil }
        }
        .accessibilityLabel(day.date.formatted(.dateTime.weekday(.wide).month().day()))
        .accessibilityValue([duration(day.total), details, previous.map { "Prior week " + duration($0.days[i].total) } ?? ""]
            .filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityHint("Open day in Timeline")
    }
}

private struct PriorMark: View {
    var body: some View {
        Capsule().fill(Color.rust).frame(height: 3)
            .overlay(Capsule().stroke(Color.canvas, lineWidth: 1))
    }
}
