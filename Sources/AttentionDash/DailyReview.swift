import SwiftUI

extension Report {
    // An explicit choice (including an empty day) wins over the most recent activity.
    func reviewDay(_ selected: Date?, now: Date = .now) -> Day {
        if let day = days.first(where: { $0.date == selected }) { return day }
        return days.last { $0.total > 0 }
            ?? days.first { $0.date == Week.calendar().startOfDay(for: now) }
            ?? days[0]
    }
}

struct DailyReview: View {
    let model: Model
    let report: Report
    let nav: Navigation

    var body: some View {
        let day = report.reviewDay(nav.day)
        VStack(spacing: 16) {
            HStack(spacing: 6) {
                ForEach(report.days) { candidate in
                    dayButton(candidate, selected: day.date == candidate.date)
                }
            }
            if day.total > 0 {
                DayCharts(model: model, day: day, nav: nav).id(day.date)
            } else {
                empty(day)
            }
        }
    }

    private func dayButton(_ day: Day, selected: Bool) -> some View {
        Button { nav.open(.timeline, day: day.date) } label: {
            VStack(spacing: 4) {
                Text(day.date, format: .dateTime.weekday(.abbreviated).day())
                    .fontWeight(selected ? .semibold : .medium)
                    .foregroundStyle(selected ? Color.accent : .muted)
                Text(day.total > 0 ? duration(day.total) : "—")
                    .font(.book(19)).foregroundStyle(selected ? Color.accent : day.total > 0 ? .ink : .muted)
            }
            .frame(minWidth: 0, maxWidth: .infinity).frame(height: 60)
            .background(selected ? Color.wash : .clear, in: RoundedRectangle(cornerRadius: 8))
        }.buttonStyle(PlainAction())
            .accessibilityLabel(day.date.formatted(.dateTime.weekday(.wide).month().day()))
            .accessibilityValue("\(duration(day.total)) active, \(duration(day.focused)) focused")
            .accessibilityAddTraits(selected ? .isSelected : [])
            .help("\(duration(day.total)) active · \(duration(day.focused)) focused")
    }

    private func empty(_ day: Day) -> some View {
        VStack(spacing: 12) {
            Text("No activity recorded").font(.book(25))
            Text(day.date, format: .dateTime.weekday(.wide).day().month(.wide)).foregroundStyle(Color.muted)
            if let latest = report.days.last(where: { $0.total > 0 }) {
                Button("Show latest active day") { nav.open(.timeline, day: latest.date) }.buttonStyle(TextLink())
            } else {
                Button("Previous week") { nav.changeWeek(to: Week.shift(model.week, -1), model: model) }
                    .buttonStyle(TextLink())
            }
            Button("Search this week") { nav.showSessions() }.buttonStyle(TextLink()).keyboardShortcut("f")
        }.frame(maxWidth: .infinity, maxHeight: .infinity).padding(.bottom, 60)
    }
}

// Keep the original ranking on the selected side so another row can be compared
// in one click. The opposite side shows the breakdown of that selection.
struct DayBreakdown: TimeBreakdown {
    let day: Day
    let selected: BreakdownSeries?
    var total: Double { day.total }

    var categories: [Category: Double] {
        if case .source(let name) = selected {
            return day.sourcesByCategory.compactMapValues { $0[name] }
        }
        return day.categories
    }

    var sources: [String: Double] {
        if case .category(let category) = selected { return day.sourcesByCategory[category] ?? [:] }
        return day.sources
    }
}

private struct DayCharts: View {
    let model: Model
    let day: Day
    let nav: Navigation
    @State private var highlighted: BreakdownSeries?
    @State private var hoveredHour: Int?
    @State private var selectedSeries: BreakdownSeries?
    @State private var selectedHour: Int?

    private var hour: Int? { selectedHour ?? (selectedSeries == nil ? hoveredHour : nil) }
    private var series: BreakdownSeries? { selectedSeries ?? (hour == nil ? highlighted : nil) }

    private var breakdown: any TimeBreakdown {
        if let hour { return day.hours[hour] }
        return DayBreakdown(day: day, selected: selectedSeries)
    }

    var body: some View {
        GeometryReader { size in
            let roomy = size.size.height >= 490
            let limit = max(7, day.categories.count)
            let chartHeight: CGFloat = roomy ? 176 : 133
            let spacing: CGFloat = roomy ? 24 : 14
            let available = size.size.height - chartHeight - spacing - 48
            let rowHeight = max(29, min(42, floor(available / CGFloat(limit))))
            ScrollView {
                VStack(spacing: spacing) {
                    hourly.frame(height: chartHeight)
                    HStack(alignment: .top, spacing: 36) {
                        BreakdownLists(breakdown: breakdown, limit: limit, rowHeight: rowHeight,
                                       highlighted: $highlighted, selected: selectedSeries,
                                       hint: "Select or clear this item for the day") { item in
                            selectedHour = nil
                            selectedSeries = item == selectedSeries ? nil : item
                        }
                    }
                }.padding(.bottom, 16)
            }
        }
    }

    private var activeColor: Color { .moss.opacity(0.52) }

    private var toolbar: some View {
        HStack(spacing: 18) {
            Text("By hour").heading()
            if let hour {
                if selectedHour != nil {
                    selection(label(hour))
                } else {
                    Text(label(hour)).fontWeight(.semibold)
                }
            }
            legend(activeColor, "\(duration(breakdown.total)) active").fixedSize()
            if let series {
                let text = "\(duration(series.seconds(in: day))) \(series.name)"
                if selectedSeries != nil {
                    selection(text)
                } else {
                    legend(.moss, text)
                }
            } else {
                let focused = hour.map { day.hours[$0].focused } ?? day.focused
                legend(.teal, "\(duration(focused)) focused")
            }
            Spacer(minLength: 8)
            CopyDay(model: model, day: day)
            Button {
                let slice = selectedHour.flatMap { Week.hourRange($0, on: day.date) }
                nav.showSessions(on: day.date, matching: selectedSeries, slice: slice)
            } label: {
                Label("Sessions", systemImage: "magnifyingglass")
            }.buttonStyle(TextLink()).fixedSize().keyboardShortcut("f").help("Search these sessions  ⌘F")
        }.lineLimit(1).frame(height: 24)
    }

    private func selection(_ label: String) -> some View {
        FilterChip(label: label) {
            selectedHour = nil
            selectedSeries = nil
        }.help("Show the whole day")
    }

    private var hourly: some View {
        let scale = TimeAxis(peak: day.hours.map(\.total).max() ?? 0)
        return VStack(spacing: 16) {
            toolbar
            HStack(spacing: 8) {
                GeometryReader { geo in
                    ForEach([0, 2, 4], id: \.self) { tick in
                        Text(scale.tick(tick))
                            .frame(width: geo.size.width, alignment: .trailing)
                            .position(x: geo.size.width / 2, y: geo.size.height * Double(4 - tick) / 4)
                    }
                }.frame(width: 28).padding(.bottom, 24).accessibilityHidden(true)
                HStack(spacing: 0) {
                    ForEach(day.hours.indices, id: \.self) { index in
                        column(index, scale: scale)
                    }
                }.background {
                    VStack(spacing: 0) {
                        Color.line.opacity(0.65).frame(height: 1)
                        Spacer()
                        Color.line.opacity(0.65).frame(height: 1)
                        Spacer()
                        Color.line.frame(height: 1)
                    }.padding(.bottom, 24)
                }
            }.font(.system(size: 11)).foregroundStyle(Color.muted)
        }
    }

    private func legend(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 10, height: 10)
            Text(text).fontWeight(.medium).truncationMode(.middle)
        }
    }

    private func label(_ index: Int) -> String {
        Week.hourRange(index, on: day.date)?.start.formatted(.dateTime.hour()) ?? "–"
    }

    private func column(_ index: Int, scale: TimeAxis) -> some View {
        let hour = day.hours[index]
        let selected = self.hour == index
        let amount = series?.seconds(in: hour) ?? hour.focused
        return Button {
            selectedSeries = nil
            selectedHour = selectedHour == index ? nil : index
        } label: {
            VStack(spacing: 0) {
                GeometryReader { geo in
                    let unit = geo.size.height / scale.maximum
                    let width = geo.size.width * 0.66
                    ZStack(alignment: .bottom) {
                        RoundedRectangle(cornerRadius: 2).fill(activeColor)
                            .frame(width: width, height: hour.total > 0 ? max(1, unit * hour.total) : 0)
                        RoundedRectangle(cornerRadius: 2).fill(series == nil ? Color.teal : .moss)
                            .frame(width: width, height: amount > 0 ? max(1, unit * amount) : 0)
                    }.frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
                }
                Color.clear.frame(height: 24)
            }
            .background(Color.moss.opacity(selected ? 0.10 : 0), in: RoundedRectangle(cornerRadius: 3))
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
            .disabled(hour.total <= 0)
            .overlay(alignment: .bottom) {
                if index.isMultiple(of: 3) {
                    Text(label(index)).fixedSize().frame(height: 24).allowsHitTesting(false)
                }
            }
            .onHover { inside in
                if inside && hour.total > 0 { hoveredHour = index }
                else if hoveredHour == index { hoveredHour = nil }
            }
            .accessibilityLabel(label(index))
            .accessibilityValue("\(duration(hour.total)) active, \(duration(hour.focused)) focused")
            .accessibilityAddTraits(selectedHour == index ? .isSelected : [])
            .accessibilityHint("Select or clear this hour")
    }
}
