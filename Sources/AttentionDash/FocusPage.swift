import SwiftUI

struct FocusPage: View {
    let report: Report
    let nav: Navigation
    let model: Model
    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                if report.blocks.isEmpty {
                    empty
                } else {
                    FocusMap(report: report, nav: nav)
                    HStack(spacing: 20) {
                        ForEach(DayPeriod.allCases) { period in
                            let seconds = report.focusTime(in: period)
                            Button { nav.open(.timeline, period: period) } label: {
                                VStack(spacing: 5) {
                                    HStack {
                                        Text(period.rawValue).foregroundStyle(Color.muted)
                                        Spacer()
                                        Text(duration(seconds)).fontWeight(.medium)
                                    }
                                    ShareTrack(value: seconds, total: report.focused, tint: .teal)
                                }.padding(.vertical, 4)
                            }.buttonStyle(PlainAction()).help("Show all sessions during these hours across the week")
                        }
                    }
                    blocks
                }
            }.padding(.bottom, 24)
        }
    }

    private var empty: some View {
        let current = model.isLatest && !model.demo
        let focusing = current && model.focusID != nil
        return VStack(alignment: .leading, spacing: 12) {
            Text(focusing ? "Focus is on" : "No focus blocks this week").font(.book(25))
            Group {
                if focusing {
                    Text("Switch to another app to start recording. Attention Dash skips its own window.")
                } else if !current {
                    Text("Only sessions you start count toward focus time.")
                } else if !model.tracking {
                    Text("Resume tracking to start a focus session.")
                } else if model.focusShortcutAvailable {
                    Text("Press ⌥⇧⌘F from any app to start a focus session. Press it again to stop.")
                } else {
                    Text("Choose Start focus above or right-click the Attention Dash icon in the menu bar and choose Start focus.")
                }
            }.foregroundStyle(Color.muted)
            if !report.entries.isEmpty {
                Button("View activity in Timeline") { nav.open(.timeline) }.buttonStyle(TextLink())
            }
        }.allWidth()
    }

    private var blocks: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            Text("Focus blocks").heading().padding(.bottom, 10)
            ForEach(report.blocks.reversed()) { block in
                Divider()
                Button { nav.open(.timeline, slice: block.interval) } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(block.context).lineLimit(1).fontWeight(.medium)
                            HStack {
                                Text((block.start..<block.end).formatted(.interval.month(.abbreviated).day().hour().minute()))
                                if block.interval.duration > block.duration {
                                    Text("· \(duration(block.interval.duration - block.duration)) excluded")
                                }
                            }.foregroundStyle(Color.muted).font(.callout).lineLimit(1)
                        }.allWidth()
                        Text(duration(block.duration)).monospacedDigit().fontWeight(.medium)
                    }.padding(.vertical, 9)
                }.buttonStyle(PlainAction()).help(block.context + "\nShow this block in Timeline")
            }
        }.allWidth()
    }
}

private struct FocusMap: View {
    let report: Report
    let nav: Navigation
    @State private var hovered: Cell?
    private struct Cell: Equatable {
        let day: Date
        let hour: Int
        let seconds: Double
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Text("Focus by hour").heading()
                Text("· \(duration(report.focused))").foregroundStyle(Color.muted)
                Spacer()
                if let hovered {
                    Text(detail(hovered)).foregroundStyle(Color.accent).fontWeight(.medium)
                } else {
                    Text("0m").font(.callout).foregroundStyle(Color.muted)
                    ForEach(0...4, id: \.self) { level in
                        RoundedRectangle(cornerRadius: 3).fill(color(Double(level) * 900)).frame(width: 15, height: 15)
                    }
                    Text("60m+").font(.callout).foregroundStyle(Color.muted)
                }
            }.padding(.bottom, 10)
            HStack(spacing: 4) {
                Color.clear.frame(width: 38, height: 10)
                ForEach(0..<24, id: \.self) { hour in
                    Text(hour.isMultiple(of: 3) ? "\(hour)" : "").font(.caption).foregroundStyle(Color.muted)
                        .frame(minWidth: 0, maxWidth: .infinity)
                }
                Text("Focus").frame(width: 64, alignment: .trailing)
            }.font(.caption).foregroundStyle(Color.muted)
            ForEach(report.days) { day in
                let clockChanges = Week.calendar().dateInterval(of: .day, for: day.date)?.duration != 86400
                HStack(spacing: 4) {
                    Button { nav.open(.timeline, day: day.date) } label: {
                        Text(day.date, format: .dateTime.weekday(.abbreviated)).frame(width: 38, height: 22, alignment: .leading)
                    }.buttonStyle(PlainAction())
                    ForEach(0..<24, id: \.self) { hour in
                        plot(Cell(day: day.date, hour: hour, seconds: day.hours[hour].focused),
                             missing: clockChanges && Week.hourRange(hour, on: day.date) == nil)
                    }
                    Button { nav.open(.timeline, day: day.date) } label: {
                        Text(duration(day.focused)).monospacedDigit()
                            .frame(width: 64, height: 22, alignment: .trailing)
                            .accessibilityLabel("\(duration(day.focused)) focused")
                    }.buttonStyle(PlainAction())
                }
            }
        }
    }
    private func plot(_ cell: Cell, missing: Bool) -> some View {
        Button {
            if let range = Week.hourRange(cell.hour, on: cell.day) {
                nav.open(.timeline, day: cell.day, slice: range)
            }
        } label: {
            RoundedRectangle(cornerRadius: 2).fill(color(cell.seconds)).frame(height: 22)
                .overlay {
                    if missing { Text("–").foregroundStyle(Color.muted) }
                    else if hovered == cell { RoundedRectangle(cornerRadius: 2).stroke(Color.ink, lineWidth: 1.5) }
                }
        }.buttonStyle(.plain).disabled(missing).accessibilityLabel(missing ? "Skipped hour" : detail(cell))
            .accessibilityHint(missing ? "" : "Show this hour in Timeline")
            .onHover { inside in
                if inside && !missing { hovered = cell } else if hovered == cell { hovered = nil }
            }
    }
    private func detail(_ cell: Cell) -> String {
        "\(cell.day.formatted(.dateTime.weekday(.abbreviated))) \(cell.hour):00  ·  \(duration(cell.seconds)) focused"
    }
    private func color(_ seconds: Double) -> Color {
        seconds > 0 ? .accent.opacity(0.18 + min(1, seconds / 3600) * 0.82) : .quiet
    }
}
