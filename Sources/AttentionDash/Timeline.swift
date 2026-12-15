import SwiftUI

extension Navigation {
    func interval(for model: Model) -> DateInterval {
        if let slice { return slice }
        if let day { return Week.calendar().dateInterval(of: .day, for: day)! }
        return model.range
    }

    func intervals(for model: Model) -> [DateInterval] {
        let range = interval(for: model)
        return period.map { period in
            Week.dates(starting: model.week).compactMap { period.interval(on: $0).intersection(with: range) }
                .filter { $0.duration > 0 }
        } ?? [range]
    }

    func matches(in model: Model) -> [Activity] {
        let range = interval(for: model)
        let query = query.trimmingCharacters(in: .whitespaces)
        let ranges = intervals(for: model)
        var rows = [Activity]()
        let prefs = model.prefs
        for item in model.sessions where item.end > range.start && item.start < range.end {
            guard source == nil || source == item.source.name,
                  query.isEmpty || [item.source.app, item.source.domain, item.source.title, item.note]
                    .contains(where: { $0?.localizedCaseInsensitiveContains(query) == true }) else { continue }
            for interval in ranges {
                guard let clipped = item.clipped(to: interval) else { continue }
                let row = Activity(clipped, prefs: prefs)
                guard category == nil || category == row.category else { continue }
                rows.append(row)
            }
        }
        return rows
    }
}

extension Array where Element == Activity {
    func groupedByDay(calendar: Calendar = Week.calendar()) -> [Date: [Activity]] {
        var groups = [Date: [Activity]]()
        for row in self {
            row.forEachDay(in: calendar) { date, part in groups[date, default: []].append(part) }
        }
        return groups
    }
}

struct Timeline: View {
    let model: Model
    let nav: Navigation

    var body: some View {
        if nav.showingSessions {
            SessionList(model: model, nav: nav)
        } else {
            DailyReview(model: model, report: model.report, nav: nav)
        }
    }
}

struct FilterChip: View {
    let label: String
    let clear: () -> Void

    var body: some View {
        Button(action: clear) {
            HStack(spacing: 6) {
                Text(label).lineLimit(1).truncationMode(.middle)
                Image(systemName: "xmark").font(.caption)
            }.font(.callout).foregroundStyle(Color.accent).padding(.horizontal, 9)
                .frame(height: 24).background(Color.wash, in: Capsule())
        }.buttonStyle(.plain).accessibilityLabel("Remove \(label) filter")
    }
}

private struct SessionList: View {
    let model: Model
    @Bindable var nav: Navigation
    @FocusState private var searching: Bool
    var body: some View {
        let matches = nav.matches(in: model)
        VStack(spacing: 12) {
            filters
            summary(matches)
            if matches.isEmpty {
                noMatches
            } else {
                let grouped = matches.groupedByDay()
                ScrollView {
                    LazyVStack(spacing: 24) {
                        ForEach(grouped.keys.sorted(by: >), id: \.self) { day in
                            let rows = grouped[day] ?? []
                            LazyVStack(alignment: .leading, spacing: 0) {
                                HStack {
                                    Button { nav.open(.timeline, day: day) } label: {
                                        Text(day, format: .dateTime.weekday(.wide).day().month(.wide)).heading()
                                    }.buttonStyle(PlainAction()).help("Review this day")
                                    Spacer()
                                    if grouped.count > 1 {
                                        Text(duration(rows.reduce(0) { $0 + $1.duration })).fontWeight(.medium)
                                    }
                                }.padding(.bottom, 10)
                                ForEach(rows.reversed()) { row in
                                    Divider()
                                    TimelineRow(row: row) { nav.editing = row.session }
                                }
                            }
                        }
                    }.padding(1)
                }.id(nav.interval(for: model))
            }
        }.padding(.bottom, 22)
            .onAppear { searching = true }
    }

    private func summary(_ matches: [Activity]) -> some View {
        let count = Set(matches.map(\.id)).count
        return HStack(spacing: 10) {
            Button(action: nav.returnToDay) {
                Label("Day view", systemImage: "chevron.left")
            }.buttonStyle(TextLink()).fixedSize().padding(.trailing, 6)
            Text("\(count) \(count == 1 ? "session" : "sessions") · \(duration(matches.reduce(0) { $0 + $1.duration }))")
                .font(.headline).fixedSize()
            if nav.slice != nil || nav.period != nil {
                let seconds = matches.reduce(0) { $0 + ($1.focus ? $1.duration : 0) }
                Text("\(duration(seconds)) focused").foregroundStyle(Color.teal).fixedSize()
            }
            if let source = nav.source {
                FilterChip(label: source) { nav.source = nil }
            }
            if let slice = nav.slice {
                FilterChip(label: (slice.start..<slice.end).formatted(.interval.month().day().hour().minute())) { nav.slice = nil }
                    .help("Session durations are clipped to this interval. Edits apply to the full session.")
            }
            Spacer(minLength: 0)
        }.frame(height: 25)
    }

    private var filters: some View {
        HStack(spacing: 8) {
            Picker("Day", selection: Binding(get: { nav.day }, set: { date in
                nav.day = date
                nav.slice = nil
            })) {
                Text("All days").tag(Date?.none)
                ForEach(Week.dates(starting: model.week), id: \.self) { date in
                    Text(date, format: .dateTime.weekday().day()).tag(Optional(date))
                }
            }.frame(width: 103)
            Picker("Time of day", selection: Binding(get: { nav.period }, set: {
                nav.period = $0
                if $0 != nil { nav.slice = nil }
            })) {
                Text("All hours").tag(DayPeriod?.none)
                ForEach(DayPeriod.allCases) { Text($0.rawValue).tag(Optional($0)) }
            }.frame(width: 132)
            Picker("Activity", selection: $nav.category) {
                Text("All activities").tag(Category?.none)
                ForEach(Category.allCases) { Text($0.rawValue).tag(Optional($0)) }
            }.frame(width: 175)
            HStack(spacing: 6) {
                Button { searching = true } label: { Image(systemName: "magnifyingglass") }
                    .buttonStyle(.plain).keyboardShortcut("f").help("Search  ⌘F")
                TextField("Search apps, sites and titles", text: $nav.query).textFieldStyle(.plain)
                    .focused($searching)
                if !nav.query.isEmpty {
                    Button { nav.query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).accessibilityLabel("Clear search")
                }
            }.padding(.horizontal, 9).frame(height: 30)
                .background(Color.card, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(searching ? Color.accent : .line).allowsHitTesting(false))
            if nav.day != nil || nav.slice != nil || nav.period != nil || nav.category != nil || nav.source != nil || !nav.query.isEmpty {
                Button("Clear") { nav.showSessions() }.buttonStyle(TextLink())
            }
        }.labelsHidden().controlSize(.large)
    }

    private var noMatches: some View {
        VStack(spacing: 12) {
            Text("No matching sessions").font(.book(26))
            Text("Change the filters or choose another week.").foregroundStyle(Color.muted)
            if model.report.entries.isEmpty {
                Button("Back to overview") { nav.open(.overview) }.buttonStyle(TextLink())
            } else {
                Button("Show all sessions") { nav.showSessions() }.buttonStyle(TextLink())
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct TimelineRow: View {
    let row: Activity
    let edit: () -> Void
    var body: some View {
        Button(action: edit) {
            HStack(spacing: 10) {
                Text(row.session.start, style: .time).font(.callout).monospacedDigit()
                    .foregroundStyle(Color.muted).frame(width: 74, alignment: .leading)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(row.source.name).fontWeight(.medium)
                        if row.focus {
                            Image(systemName: "scope").foregroundStyle(Color.teal)
                                .accessibilityLabel("Focus session").help("Part of a focus session")
                        }
                    }
                    if let note = row.session.note {
                        Text(note).foregroundStyle(Color.accent).font(.callout).help(note)
                    }
                    if let title = row.source.title {
                        Text(title).foregroundStyle(Color.muted).font(.callout).help(title)
                    }
                }.lineLimit(1).allWidth()
                Text(row.category.rawValue).lineLimit(1).font(.callout).foregroundStyle(Color.muted)
                    .frame(width: 155, alignment: .leading)
                Text(duration(row.duration)).monospacedDigit().frame(width: 90, alignment: .trailing)
            }.padding(.vertical, 10)
        }.buttonStyle(PlainAction()).accessibilityHint("Edit session or create a rule")
    }
}

struct CategoryField: View {
    @Binding var labels: Labels
    var automatic = "Automatic"
    var body: some View {
        Picker("Category", selection: $labels.category) {
            Text(automatic).tag(Category?.none)
            ForEach(Category.allCases) { Text($0.rawValue).tag(Optional($0)) }
        }
    }
}

struct SessionEditor: View {
    let model: Model
    let item: Session
    let clipped: Bool
    @State private var edits: Labels
    @State private var note: String
    @State private var rule: Rule?
    @State private var deleting = false
    @Environment(\.dismiss) private var dismiss
    init(model: Model, selection: Session) {
        self.model = model
        let original = model.sessions.first { $0.id == selection.id } ?? selection
        item = original
        clipped = selection.duration < original.duration
        _edits = State(initialValue: Labels(category: original.edits.category, focus: original.edits.focus))
        _note = State(initialValue: original.note ?? "")
    }

    private var preview: Activity {
        var draft = item
        draft.edits = edits
        return Activity(draft, prefs: model.prefs)
    }

    var body: some View {
        let current = preview
        VStack(alignment: .leading, spacing: 16) {
            Text(item.source.name).font(.book(25)).lineLimit(2)
            if let title = item.source.title { Text(title).lineLimit(4).textSelection(.enabled) }
            Text((item.start..<item.end).formatted(.interval.month().day().hour().minute()) + " · " + duration(item.duration))
                .foregroundStyle(.secondary)
            if clipped {
                Text("Changes apply to the full session.").font(.callout).foregroundStyle(Color.rust)
            }
            Divider()
            Text(current.category.rawValue).font(.callout)
            Form {
                CategoryField(labels: $edits)
                if item.focusID != nil {
                    Toggle("Count toward this focus session", isOn: Binding(
                        get: { edits.focus != false },
                        set: { edits.focus = $0 ? nil : false }
                    ))
                }
                if item.note != nil { TextField("Note", text: $note) }
            }
            HStack {
                if edits.hasOverride || (item.focusID != nil && edits.focus == false) {
                    Button(item.focusID == nil ? "Reset to automatic" : "Reset edits") {
                        edits = Labels()
                    }.buttonStyle(.borderless)
                }
                Spacer()
                Button("Create a rule…") {
                    rule = Rule(field: item.source.domain == nil ? .app : .domain,
                                pattern: item.source.name, labels: Labels(category: edits.category))
                }
            }
            Divider()
            HStack {
                Button("Delete", role: .destructive) { deleting = true }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save session") {
                    let revisedNote = note == (item.note ?? "") ? nil : note
                    if model.edit(item.id, edits: edits, note: revisedNote) { dismiss() }
                }.keyboardShortcut(.defaultAction)
            }
        }.padding(25).background(Color.canvas).frame(width: 480)
            .sheet(item: $rule) { value in RuleEditor(model: model, rule: value) }
            .alert("Delete this session?", isPresented: $deleting) {
                Button("Delete", role: .destructive) { model.delete(item.id); dismiss() }
                Button("Cancel", role: .cancel) {}
            }
    }
}
