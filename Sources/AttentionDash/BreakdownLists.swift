import SwiftUI

// The weekly, daily and hourly views all rank the same two dimensions.
protocol TimeBreakdown {
    var total: Double { get }
    var categories: [Category: Double] { get }
    var sources: [String: Double] { get }
}

extension Report: TimeBreakdown {}
extension Day: TimeBreakdown {}
extension Hour: TimeBreakdown {}

enum BreakdownSeries: Equatable {
    case category(Category)
    case source(String)

    var name: String {
        switch self {
        case .category(let category): category.rawValue
        case .source(let name): name
        }
    }

    func seconds(in period: any TimeBreakdown) -> Double {
        switch self {
        case .category(let category): period.categories[category, default: 0]
        case .source(let name): period.sources[name, default: 0]
        }
    }
}

struct BreakdownLists: View {
    let breakdown: any TimeBreakdown
    let limit: Int
    let rowHeight: CGFloat
    @Binding var highlighted: BreakdownSeries?
    var selected: BreakdownSeries?
    let hint: String
    let select: (BreakdownSeries) -> Void

    var body: some View {
        let categories = ranked(breakdown.categories, by: \.rawValue)
        let sources = ranked(breakdown.sources, by: \.self)
        let peak = max(categories.first?.value ?? 0, sources.first?.value ?? 0)
        Group {
            VStack(spacing: 0) {
                HStack {
                    Text("Activities").heading().fixedSize()
                    if case .source(let name) = selected {
                        Text("· \(name)").foregroundStyle(Color.muted).lineLimit(1).truncationMode(.middle)
                    }
                }.allWidth().padding(.bottom, 8)
                ForEach(categories, id: \.key) { category, time in
                    row(.category(category), time: time, peak: peak, tint: .moss)
                }
            }.frame(minWidth: 0, maxWidth: .infinity)
            VStack(spacing: 0) {
                HStack {
                    Text("Apps & sites").heading().fixedSize()
                    if case .category(let category) = selected {
                        Text("· \(category.rawValue)").foregroundStyle(Color.muted).lineLimit(1)
                    }
                    Spacer()
                    if sources.count > limit {
                        Menu("All \(sources.count)") {
                            ForEach(sources, id: \.key) { name, time in
                                Button("\(name)  ·  \(duration(time))") { select(.source(name)) }
                            }
                        }
                        .menuStyle(.borderlessButton).fixedSize()
                        .accessibilityLabel("All \(sources.count) apps and sites")
                    }
                }.padding(.bottom, 8)
                ForEach(sources.prefix(limit), id: \.key) { name, time in
                    row(.source(name), time: time, peak: peak, tint: .teal)
                }
            }.frame(minWidth: 0, maxWidth: .infinity)
        }
    }

    private func ranked<Key>(_ values: [Key: Double], by label: (Key) -> String) -> [(key: Key, value: Double)] {
        values.sorted { $0.value == $1.value ? label($0.key) < label($1.key) : $0.value > $1.value }
    }

    private func row(_ series: BreakdownSeries, time: Double, peak: Double, tint: Color) -> some View {
        Button { select(series) } label: {
            VStack(spacing: 4) {
                HStack {
                    if selected == series {
                        Image(systemName: "checkmark").foregroundStyle(Color.accent)
                    }
                    Text(series.name).lineLimit(1)
                    Spacer(minLength: 0)
                    Text(duration(time)).monospacedDigit().fontWeight(.medium).fixedSize()
                }
                ShareTrack(value: time, total: peak, tint: tint)
            }.frame(height: rowHeight)
        }.buttonStyle(PlainAction())
            .onHover { inside in
                if inside { highlighted = series } else if highlighted == series { highlighted = nil }
            }
            .help("\(series.name) · \(percent(time, of: breakdown.total)) of active time")
            .accessibilityAddTraits(selected == series ? .isSelected : [])
            .accessibilityHint(hint)
    }
}
