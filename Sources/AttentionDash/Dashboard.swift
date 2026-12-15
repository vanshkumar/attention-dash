import SwiftUI

enum Page: String, CaseIterable, Identifiable {
    case overview = "Overview", timeline = "Timeline", focus = "Focus", rules = "Rules", preferences = "Settings"
    var id: String { rawValue }
    var weekly: Bool { self != .rules && self != .preferences }
}

@Observable @MainActor
final class Navigation {
    var preview: Model?
    var page = Page.overview
    var showingSessions = false
    var category: Category?
    var day: Date?
    var slice: DateInterval?
    var source: String?
    var period: DayPeriod?
    var query = ""
    var editing: Session?
    var editRule: Rule?

    func open(_ page: Page, category: Category? = nil,
              day: Date? = nil, slice: DateInterval? = nil, source: String? = nil,
              period: DayPeriod? = nil) {
        self.category = category
        self.day = day
        self.slice = slice
        self.source = source
        self.period = period
        query = ""
        showingSessions = category != nil || source != nil || slice != nil || period != nil
        self.page = page
    }

    func showSessions(on day: Date? = nil, matching series: BreakdownSeries? = nil, slice: DateInterval? = nil) {
        open(.timeline, day: day, slice: slice)
        switch series {
        case .category(let value): category = value
        case .source(let value): source = value
        case nil: break
        }
        showingSessions = true
    }

    func returnToDay() {
        open(.timeline, day: day ?? slice.map { Week.calendar().startOfDay(for: $0.start) })
    }

    func changeWeek(to date: Date, model: Model) {
        slice = nil
        day = nil
        model.select(date)
    }

    func showDay(_ date: Date, model: Model) {
        if Week.range(date).start != model.week { model.select(date) }
        open(.timeline, day: Week.calendar().startOfDay(for: date))
    }

    func reconcileWeek(_ week: Date) {
        if let day, Week.range(day).start != week { self.day = nil }
        if let slice, Week.range(slice.start).start != week { self.slice = nil }
    }
}

struct Dashboard: View {
    let live: Model
    @State private var nav = Navigation()
    @State private var choosingWeek = false
    @State private var compare = false
    private var model: Model { nav.preview ?? live }

    init(live: Model, navigation: Navigation = Navigation()) {
        self.live = live
        _nav = State(initialValue: navigation)
    }

    var body: some View {
        VStack(spacing: 0) {
            masthead
            if nav.page.weekly { weekPicker }
            if let warning = model.chromeStatus {
                HStack {
                    Image(systemName: "exclamationmark.triangle")
                    Text(warning).allWidth()
                    Button("Retry") { model.retryChrome() }
                }.font(.callout).padding(10).background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                    .padding(.bottom, 12)
            }
            if !model.storageReady {
                ContentUnavailableView("Tracking stopped", systemImage: "internaldrive",
                                       description: Text("Reopen Attention Dash to retry local storage."))
            } else {
                content.id(model.demo)
            }
        }
        .padding(.horizontal, 40).padding(.top, 25)
        .frame(maxWidth: 1160, maxHeight: .infinity, alignment: .top)
        .frame(minWidth: 960, maxWidth: .infinity, minHeight: 650)
        .ignoresSafeArea()
        .background(Color.canvas)
        .foregroundStyle(Color.ink)
        .tint(Color.accent)
        .onChange(of: model.demo) { compare = false }
        .onChange(of: model.week) { _, week in
            nav.reconcileWeek(week)
            compare = false
        }
        .sheet(item: $nav.editing) { item in SessionEditor(model: model, selection: item) }
        .sheet(item: $nav.editRule) { rule in RuleEditor(model: model, rule: rule) }
        .alert("Attention Dash", isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {
            Button("OK") { model.message = nil }
        } message: { Text(model.message ?? "") }
        .preferredColorScheme(model.prefs.appearance.map { $0 == .dark ? .dark : .light })
    }

    @ViewBuilder private var content: some View {
        switch nav.page {
        case .timeline: Timeline(model: model, nav: nav)
        case .overview:
            let report = model.report
            if report.entries.isEmpty {
                empty
            } else {
                Overview(report: report, previous: compare && model.hasComparableTime ? model.comparison : nil, nav: nav)
                    .id(model.week)
            }
        case .focus:
            FocusPage(report: model.report, nav: nav, model: model).id(model.week)
        case .rules: RulesPage(model: model, nav: nav)
        case .preferences: PreferencesPage(model: model, nav: nav, showSample: showSample)
        }
    }

    private func showSample() {
        let sample = Model(demo: true)
        sample.configure { $0.appearance = model.prefs.appearance }
        nav.preview = sample
        nav.open(.overview)
    }

    private var empty: some View {
        VStack(spacing: 14) {
            Text(model.isLatest && model.tracking && !model.demo ? "A fresh week" : "No activity this week")
                .font(.book(30))
            Text(model.isLatest && !model.demo ?
                 (model.tracking ? "Spend a few seconds in another app to see it here." : "Click Paused above to resume tracking.") :
                    "Choose a different week to review.")
                .foregroundStyle(Color.muted)
            HStack(spacing: 12) {
                if model.demo {
                    if model.week == model.sampleWeek {
                        Button("Reload sample", action: showSample)
                    } else {
                        Button("Back to sample week") { model.select(model.sampleWeek) }
                    }
                } else if model.previous.total > 0 {
                    Button("Review previous week") { nav.changeWeek(to: Week.shift(model.week, -1), model: model) }
                        .buttonStyle(.borderedProminent)
                } else {
                    Button("Explore a sample week", action: showSample).buttonStyle(.borderedProminent)
                }
            }.controlSize(.large).padding(.top, 6)
        }.frame(maxWidth: .infinity, maxHeight: .infinity).padding(.bottom, 65)
    }

    private var masthead: some View {
        HStack(spacing: 0) {
            Dash(glasses: nav.page == .focus).frame(width: 52, height: 48)
            Text("Attention Dash").font(.book(21)).padding(.leading, 9).padding(.trailing, 30)
            ForEach(Page.allCases.filter { $0 != .rules }) { link($0) }
            Spacer(minLength: 12)
            if model.demo {
                Text("Sample week").foregroundStyle(Color.rust)
                    .help("Edits are temporary and stay separate from your data.")
                if !live.demo {
                    Button("My data ↩") { nav.preview = nil; nav.open(.overview) }
                        .buttonStyle(TextLink()).padding(.leading, 14)
                } else {
                    Text("  ·  Edits are temporary").foregroundStyle(Color.muted)
                }
            }
            if !live.demo {
                if !model.demo {
                    Button { live.toggleFocus() } label: {
                        Label(live.focusID == nil ? "Start focus" : "Stop focus",
                              systemImage: live.focusID == nil ? "scope" : "stop.circle.fill")
                    }
                    .buttonStyle(TextLink()).disabled(!live.tracking)
                    .help(!live.tracking ? "Resume tracking to start focus" :
                            (live.focusShortcutAvailable ? "Start or stop focus from any app  ⌥⇧⌘F" : "Start or stop a focus session"))
                }
                Button { live.configure { $0.paused.toggle() } } label: {
                    HStack(spacing: 7) {
                        Circle().fill(live.tracking ? Color.moss : .rust).frame(width: 7, height: 7)
                        Text(live.tracking ? "Tracking" : "Paused")
                        Image(systemName: live.tracking ? "pause.fill" : "play.fill").font(.caption)
                    }.padding(7)
                }.buttonStyle(PlainAction()).disabled(!live.storageReady)
                    .foregroundStyle(Color.muted).padding(.leading, 12)
                    .accessibilityLabel(live.tracking ? "Pause tracking" : "Resume tracking")
                    .help(live.focusID != nil ? "Pause tracking and end this focus session" :
                            (live.tracking ? "Pause tracking on this Mac" : "Resume tracking on this Mac"))
            }
        }
        .lineLimit(1)
        .padding(.bottom, 10)
        .overlay(alignment: .bottom) { Color.line.frame(height: 1) }
        .padding(.bottom, nav.page.weekly ? 0 : 20)
    }

    private func link(_ page: Page) -> some View {
        let index = (Page.allCases.firstIndex(of: page) ?? 0) + 1
        let selected = nav.page == page || (page == .preferences && nav.page == .rules)
        return Button { nav.page = page } label: {
            Text(page.rawValue)
                .font(.system(size: 14, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? Color.accent : .muted)
                .padding(.horizontal, 12).frame(height: 38)
                .overlay(alignment: .bottom) {
                    if selected { Color.accent.frame(height: 2).padding(.horizontal, 12) }
                }
        }.buttonStyle(PlainAction())
            .accessibilityAddTraits(selected ? .isSelected : [])
            .keyboardShortcut(KeyEquivalent(Character(String(index))), modifiers: .command)
            .help("\(page.rawValue)  ⌘\(index)")
    }

    private var choosingDay: Bool { nav.page == .timeline && !nav.showingSessions }

    private var weekPicker: some View {
        HStack(spacing: 4) {
            Button { choosingWeek = true } label: {
                Text((model.range.start..<model.range.end.addingTimeInterval(-1)).formatted(.interval.month(.abbreviated).day().year()))
                    .font(.book(28)).lineLimit(1).minimumScaleFactor(0.8)
                    .accessibilityAddTraits(.isHeader)
            }
            .buttonStyle(PlainAction()).help(choosingDay ? "Jump to a day" : "Jump to a week")
            .popover(isPresented: $choosingWeek) {
                DatePicker(choosingDay ? "Jump to day" : "Jump to week", selection: Binding(get: {
                    choosingDay ? model.report.reviewDay(nav.day).date : model.week
                }, set: { date in
                    if choosingDay {
                        nav.showDay(date, model: model)
                    } else {
                        nav.changeWeek(to: date, model: model)
                    }
                    choosingWeek = false
                }), in: ...(model.demo ? max(model.week, Week.shift(model.sampleWeek, 1).addingTimeInterval(-1)) : Date()), displayedComponents: .date)
                .datePickerStyle(.graphical).labelsHidden().padding()
            }
            arrow(-1).padding(.leading, 10)
            arrow(1)
            if model.demo && model.week != model.sampleWeek {
                Button("Sample week") { nav.changeWeek(to: model.sampleWeek, model: model) }.buttonStyle(TextLink()).padding(.leading, 8)
            } else if !model.demo && !model.isLatest {
                Button("This week") { nav.changeWeek(to: .now, model: model) }.buttonStyle(TextLink()).padding(.leading, 8)
            }
            Spacer()
            if !model.demo && (nav.page == .timeline || nav.page == .overview) {
                Button("Today") { nav.showDay(.now, model: model) }
                    .buttonStyle(TextLink()).keyboardShortcut("t").help("Today in Timeline  ⌘T")
                    .padding(.trailing, 12)
            }
            if nav.page == .timeline && !model.demo {
                Button("Yesterday") {
                    nav.showDay(Week.calendar().date(byAdding: .day, value: -1, to: .now)!, model: model)
                }.buttonStyle(TextLink())
            } else if nav.page == .overview {
                if model.hasComparableTime {
                    Toggle(model.isLatest ? "Compare week to date" : "Compare prior week", isOn: $compare)
                        .toggleStyle(.switch).controlSize(.small).foregroundStyle(Color.muted)
                        .help(model.isLatest ? "Through the same local time last week" : "Compare two complete weeks")
                        .padding(.trailing, 12)
                }
                if model.sessions.last.map({ $0.end > model.week }) == true {
                    CopyWeek(model: model).id(model.week)
                }
            }
        }.frame(height: 72)
    }

    private func arrow(_ amount: Int) -> some View {
        let back = amount < 0
        let disabled = !back && (model.demo ? model.week >= model.sampleWeek : model.isLatest)
        return Button { nav.changeWeek(to: Week.shift(model.week, amount), model: model) } label: {
            Image(systemName: back ? "chevron.left" : "chevron.right")
                .font(.system(size: 12, weight: .medium)).frame(width: 28, height: 29)
        }.buttonStyle(PlainAction()).disabled(disabled).opacity(disabled ? 0.3 : 1)
            .accessibilityLabel(back ? "Previous week" : "Next week")
            .keyboardShortcut(back ? "[" : "]")
            .help(back ? "Previous week  ⌘[" : "Next week  ⌘]")
    }
}
