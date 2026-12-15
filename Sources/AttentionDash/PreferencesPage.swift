import SwiftUI
import ServiceManagement

extension Preferences {
    mutating func upsertRule(_ rule: Rule) {
        rules.removeAll { $0.id == rule.id }
        rules.append(rule)
    }
}

struct RulePreview {
    private(set) var matches = 0
    private(set) var seconds = 0.0
    private(set) var changes = 0

    init(_ rule: Rule, sessions: [Session], range: DateInterval, prefs: Preferences) {
        let previous = prefs.rules.first { $0.id == rule.id }
        var proposed = prefs
        proposed.upsertRule(rule)
        for session in sessions {
            guard let part = session.clipped(to: range) else { continue }
            if rule.matches(part.source) {
                matches += 1
                seconds += part.duration
            } else if previous?.matches(part.source) != true {
                continue
            }
            // Editing a pattern can also change the category of a former match.
            if part.labels(prefs).category != part.labels(proposed).category { changes += 1 }
        }
    }
}

struct RulesPage: View {
    let model: Model
    let nav: Navigation
    @State private var removing: Rule?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Button { nav.page = .preferences } label: {
                    Label("Settings", systemImage: "chevron.left")
                }.buttonStyle(TextLink())
                HStack {
                    Text("Classification rules").heading()
                    Spacer()
                    Button { nav.editRule = Rule(field: .app, pattern: "", labels: Labels()) } label: {
                        Label("New rule", systemImage: "plus")
                    }.keyboardShortcut("n").buttonStyle(.borderedProminent)
                }
                if model.prefs.rules.isEmpty {
                    Text("Apps and sites are categorized automatically. Add a rule here or from a session in Timeline.")
                        .foregroundStyle(Color.muted)
                } else {
                    Text("Rules apply across all weeks. The first matching rule with a category wins. Session edits take priority.")
                        .foregroundStyle(Color.muted)
                }
                ForEach(model.prefs.rules.reversed()) { rule in
                    Divider()
                    HStack {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("\(rule.field.rawValue) · \(rule.pattern)").font(.headline).lineLimit(2).help(rule.pattern)
                            Text(rule.labels.category?.rawValue ?? "Inactive rule from an earlier version")
                                .foregroundStyle(Color.muted)
                        }.allWidth()
                        Button("Edit") { nav.editRule = rule }
                        Button(role: .destructive) { removing = rule } label: {
                            Label("Remove rule", systemImage: "trash").labelStyle(.iconOnly)
                        }.help("Remove rule")
                    }
                }
                Text("Built-in categories").heading().padding(.top, 4)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Category.allCases.filter { $0 != .other }) { category in
                        if category != .building { Divider() }
                        let apps = Classifier.apps.first { $0.0 == category }?.1.sorted() ?? []
                        let sites = Classifier.domains.first { $0.0 == category }?.1 ?? []
                        DisclosureGroup {
                            VStack(alignment: .leading, spacing: 8) {
                                if !apps.isEmpty { Text("Apps · " + apps.joined(separator: ", ")) }
                                Text("Sites · " + sites.joined(separator: ", "))
                            }.allWidth().foregroundStyle(Color.muted).padding(.top, 6)
                        } label: {
                            Text(category.rawValue)
                        }.padding(.vertical, 10)
                    }
                }.padding(.leading, 3)
            }.padding(.bottom, 24)
        }.alert("Remove this rule?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                presenting: removing) { rule in
            Button("Remove rule", role: .destructive) {
                model.configure { $0.rules.removeAll { $0.id == rule.id } }
            }
            Button("Cancel", role: .cancel) {}
        } message: { rule in
            Text("Removing “\(rule.pattern)” can change categories across all weeks. Your session edits stay in place.")
        }
    }
}

struct RuleEditor: View {
    let model: Model
    @State var rule: Rule
    @State private var drafts = [Rule.Field: String]()
    @State private var saveFailed = false
    @Environment(\.dismiss) private var dismiss

    private var candidate: Rule {
        var value = rule
        let raw = rule.pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        value.pattern = rule.field == .domain ? Source.hostname(raw) ?? "" : raw
        return value
    }

    private var recent: [String] {
        guard rule.field != .title else { return [] }
        let range = model.range
        var names = [String]()
        for item in model.sessions.reversed() where item.start < range.end && item.end > range.start {
            guard let name = rule.field == .app ? item.source.app : item.source.domain,
                  !names.contains(name) else { continue }
            names.append(name)
            if names.count == 12 { break }
        }
        return names
    }

    private func guidance(_ pattern: String) -> String {
        switch rule.field {
        case .app:
            "Use the app name or bundle ID. Capitalization doesn’t matter."
        case .domain:
            pattern.isEmpty ? "Enter a site or paste a link. Only the hostname is saved." :
                "Matches \(pattern) and its subdomains. Only the hostname is saved."
        case .title:
            model.prefs.retentionDays == 0 ? "Title saving is off. Enable it in Settings for new matches. The rule text stays until you delete it." :
                "Matches text in saved Chrome titles. The rule text stays even after titles expire."
        }
    }

    var body: some View {
        let value = candidate
        let names = recent
        let editing = model.prefs.rules.contains { $0.id == rule.id }
        VStack(alignment: .leading, spacing: 14) {
            Text(editing ? "Edit rule" : "New rule").font(.book(25))
            Form {
                Picker("Match", selection: $rule.field) {
                    ForEach(Rule.Field.allCases) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented)
                .onChange(of: rule.field) { old, new in
                    drafts[old] = rule.pattern
                    rule.pattern = drafts[new] ?? ""
                }
                LabeledContent("Pattern") {
                    TextField("Pattern", text: $rule.pattern, prompt: Text(rule.field == .app ? "Obsidian" : rule.field == .domain ? "example.com" : "lecture"))
                        .labelsHidden()
                    if !names.isEmpty {
                        Menu("Recent") {
                            ForEach(names, id: \.self) { name in
                                Button(name) { rule.pattern = name }
                            }
                        }.fixedSize().help("Choose from the selected week")
                    }
                }
                Text(guidance(value.pattern)).font(.callout).foregroundStyle(Color.muted)
                CategoryField(labels: $rule.labels, automatic: "No override")
            }
            preview(value)
            Text("Saving puts this rule first across all weeks. Your session edits take priority.")
                .font(.callout).foregroundStyle(Color.muted)
            if saveFailed {
                Text("Couldn’t save this rule. Your changes are still here.").foregroundStyle(Color.rust)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save rule") {
                    if model.saveRule(value) { dismiss() }
                    else { saveFailed = true }
                }.keyboardShortcut(.defaultAction).disabled(value.pattern.isEmpty || !value.labels.hasOverride)
            }
        }.padding(25).background(Color.canvas).frame(width: 486)
    }

    private func preview(_ value: Rule) -> some View {
        let range = model.range
        return VStack(alignment: .leading, spacing: 5) {
            Text("Preview · " + (range.start..<range.end.addingTimeInterval(-1)).formatted(.interval.month(.abbreviated).day().year()))
                .font(.callout).foregroundStyle(Color.muted)
            if value.pattern.isEmpty {
                Text("Enter a pattern to see matches.")
            } else {
                let result = RulePreview(value, sessions: model.sessions, range: range, prefs: model.prefs)
                Text("\(result.matches) \(result.matches == 1 ? "match" : "matches") · \(duration(result.seconds))")
                    .fontWeight(.medium).monospacedDigit()
                Text(!value.labels.hasOverride ? "Choose a category." :
                    "\(result.changes) \(result.changes == 1 ? "session" : "sessions") would change this week.")
            }
        }.allWidth().padding(12).background(Color.quiet, in: RoundedRectangle(cornerRadius: 8))
    }
}

struct PreferencesPage: View {
    let model: Model
    let nav: Navigation
    let showSample: () -> Void
    @State private var confirming = false
    @State private var app = ""
    @State private var site = ""
    private func binding<T>(_ key: WritableKeyPath<Preferences,T>) -> Binding<T> {
        Binding(get: { model.prefs[keyPath: key] }, set: { value in model.configure { $0[keyPath: key] = value } })
    }

    var body: some View {
        Form {
            Section {
                Picker("Appearance", selection: binding(\.appearance)) {
                    Text("System").tag(Preferences.Appearance?.none)
                    Text("Light").tag(Preferences.Appearance.light)
                    Text("Dark").tag(Preferences.Appearance.dark)
                }.pickerStyle(.segmented)
            }
            Section("Tracking") {
                Toggle("Pause tracking", isOn: binding(\.paused)).disabled(model.demo)
                Toggle("Launch at login", isOn: Binding(get: { model.loginStatus == .enabled || model.loginStatus == .requiresApproval },
                                                       set: model.setLogin)).disabled(model.demo)
                if model.loginStatus == .requiresApproval {
                    Button("Approve in Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                }
                Stepper("Idle after \(model.prefs.idleMinutes) minutes", value: binding(\.idleMinutes), in: 1...60)
                LabeledContent("Chrome") {
                    Button("Retry Automation") { model.retryChrome() }.disabled(model.demo)
                }
                Text("Only the foreground app counts. Chrome is sampled every five seconds and requires Automation permission. Private windows and Attention Dash are skipped.").font(.callout).foregroundStyle(Color.muted)
            }
            if !model.demo {
                Section("Focus") {
                    LabeledContent("Start or stop focus from any app",
                                   value: model.focusShortcutAvailable ? "⌥⇧⌘F" : "⌥⇧⌘F unavailable")
                    Text("Only sessions you start count toward focus. Use the shortcut or dashboard, or right-click the menu bar icon. Pausing tracking, locking your Mac or putting it to sleep ends the session.")
                        .font(.callout).foregroundStyle(Color.muted)
                }
            }
            Section {
                Button { nav.page = .rules } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Classification rules").font(.headline)
                            Text("Set the category for an app, site or title.")
                                .font(.callout).foregroundStyle(Color.muted)
                        }
                        Spacer()
                        if !model.prefs.rules.isEmpty { Text("\(model.prefs.rules.count)").foregroundStyle(Color.muted) }
                        Image(systemName: "chevron.right").foregroundStyle(Color.accent)
                    }
                }.buttonStyle(PlainAction()).help("Classification rules  ⌘4")
            }
            Section("Privacy & classification") {
                Picker("Keep Chrome tab titles", selection: binding(\.retentionDays)) {
                    Text("Never").tag(0)
                    ForEach([7, 14, 30, 60, 90], id: \.self) { Text("\($0) days").tag($0) }
                }
                Text("Shortening retention permanently removes older titles. Recorded time, domains, notes and rules remain. Labels based on titles can change.").font(.callout).foregroundStyle(Color.muted)
                Toggle("Use Apple’s on-device model for ambiguous titles", isOn: binding(\.modelEnabled))
                Text(Prediction.available ? "Uses saved tab titles for new activity. Only categories are suggested." :
                        "Apple’s on-device model is unavailable. Local rules will continue to work.").font(.callout).foregroundStyle(Color.muted)
            }
            Section("Exclude from future tracking") {
                exclusions(field: $app, key: \.excludedApps, domain: false)
                exclusions(field: $site, key: \.excludedDomains, domain: true)
            }
            Section("Local history") {
                if !model.demo { Button("Explore a sample week", action: showSample) }
                HStack {
                    Text(model.demo ? "This preview is held in memory." : "Stored on this Mac in Application Support → Attention Dash.")
                    Spacer()
                    Button(model.demo ? "Clear sample…" : "Delete history…", role: .destructive) { confirming = true }
                }
            }
        }.formStyle(.grouped).scrollContentBackground(.hidden)
            .alert(model.demo ? "Clear sample activity?" : "Permanently delete all activity?", isPresented: $confirming) {
                Button(model.demo ? "Clear sample" : "Delete all activity", role: .destructive) {
                    if model.clear() { nav.open(.preferences) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(model.demo ? "This clears the in-memory preview. Your own history stays on this Mac." :
                    "This removes every session, including titles, notes and corrections. Rules and settings are kept.")
            }
    }

    private func exclusions(field: Binding<String>, key: WritableKeyPath<Preferences,[String]>, domain: Bool) -> some View {
        let input = field.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let value = domain ? Source.hostname(input) ?? "" : input
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField(domain ? "Domain" : "App", text: field, prompt: Text(domain ? "example.com" : "App name or bundle ID"))
                Button("Exclude") {
                    if model.configure({ $0[keyPath: key].append(value) }) { field.wrappedValue = "" }
                }.disabled(value.isEmpty || model.prefs[keyPath: key].contains { $0.caseInsensitiveCompare(value) == .orderedSame })
            }
            ForEach(model.prefs[keyPath: key], id: \.self) { pattern in
                HStack {
                    Text(pattern)
                    Spacer()
                    Button("Remove") { model.configure { $0[keyPath: key].removeAll { $0 == pattern } } }
                }
            }
        }
    }
}
