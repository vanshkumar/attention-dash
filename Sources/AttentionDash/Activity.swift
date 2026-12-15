import Foundation

enum Category: String, CaseIterable, Codable, Identifiable, Sendable {
    case building = "Building & coding"
    case learning = "Reading & learning"
    case creating = "Writing & design"
    case communication = "Communication"
    case planning = "Planning & admin"
    case entertainment = "Entertainment"
    case social = "Social media"
    case other = "Other"
    var id: String { rawValue }
}

struct Source: Codable, Equatable, Sendable {
    static let chrome = "com.google.Chrome"
    var bundle: String
    var app: String
    var domain: String?
    var title: String?
    var name: String { domain ?? app }

    static func hostname(_ input: String) -> String? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: value.contains("://") ? value : "https://" + value),
              ["http","https"].contains(url.scheme?.lowercased()),
              let host = url.host()?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")),
              !host.isEmpty, !host.contains("%") else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    static func web(url: String, title: String, saveTitle: Bool) -> Source {
        var result = Source(bundle: chrome, app: "Google Chrome")
        guard let scheme = URL(string: url)?.scheme?.lowercased(), ["http","https"].contains(scheme),
              let host = hostname(url) else { return result }
        result.domain = host
        if saveTitle {
            // Some tabs display an address as their title. Never persist that address.
            var clean = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(512))
            // Chrome may omit the scheme and keep a port, including on local servers.
            let escapedHost = NSRegularExpression.escapedPattern(for: host)
            let address = #"(?i)(?:[a-z][a-z0-9+.-]*://|(?:(?:[\w-]+\.)+[\w-]+|localhost|\#(escapedHost))(?::\d+)?[/?#])\S*"#
            clean = clean.replacingOccurrences(of: address,
                                               with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !clean.isEmpty, clean != host { result.title = clean }
        }
        return result
    }

    func matchesDomain(_ pattern: String) -> Bool {
        guard let domain, !pattern.isEmpty else { return false }
        let pattern = pattern.lowercased()
        return domain == pattern || domain.hasSuffix("." + pattern)
    }

    func matchesApp(_ pattern: String) -> Bool {
        bundle.caseInsensitiveCompare(pattern) == .orderedSame || app.caseInsensitiveCompare(pattern) == .orderedSame
    }
}

struct Labels: Codable, Equatable, Sendable {
    var category: Category?
    var focus: Bool?
    // Round-trip earlier recordings and rules without using old ratings in reports.
    var intention: String?

    var hasOverride: Bool { category != nil }
}

struct Rule: Identifiable, Equatable, Codable, Sendable {
    enum Field: String, CaseIterable, Identifiable, Codable, Sendable {
        case app = "App", domain = "Domain", title = "Title contains"
        var id: String { rawValue }
    }
    var id = UUID()
    var field: Field
    var pattern: String
    var labels: Labels
    func matches(_ source: Source) -> Bool {
        guard !pattern.isEmpty else { return false }
        switch field {
        case .app: return source.matchesApp(pattern)
        case .domain: return source.matchesDomain(pattern)
        case .title: return source.title?.localizedCaseInsensitiveContains(pattern) == true
        }
    }
}

struct Preferences: Codable, Equatable, Sendable {
    enum Appearance: String, Codable, Sendable { case light, dark }
    var appearance: Appearance? // No override follows macOS, including for older settings.
    var paused = false
    var idleMinutes = 5
    var retentionDays = 30
    var modelEnabled = false
    var rules: [Rule] = []
    var excludedApps: [String] = []
    var excludedDomains: [String] = []

    func excludes(_ source: Source) -> Bool {
        excludedApps.contains(where: source.matchesApp) || excludedDomains.contains(where: source.matchesDomain)
    }
}

struct Session: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var start: Date
    var end: Date
    var source: Source
    var predicted: Category?
    var archived = Labels()
    var edits = Labels()
    var note: String?
    // One ID for all recorded visits between a manual start and stop.
    var focusID: UUID?
    // An edit can remove a visit from a block. Legacy eligibility cannot create one.
    var includedFocusID: UUID? { edits.focus == false ? nil : focusID }
    var duration: TimeInterval { max(0, end.timeIntervalSince(start)) }

    func clipped(to range: DateInterval) -> Session? {
        guard range.duration > 0, end > range.start, start < range.end else { return nil }
        var copy = self
        copy.start = max(range.start, start)
        copy.end = min(range.end, end)
        return copy
    }

    func labels(_ prefs: Preferences) -> Labels {
        let rule = prefs.rules.last { $0.labels.category != nil && $0.matches(source) }
        let category = edits.category ?? rule?.labels.category ?? archived.category ?? predicted ?? Classifier.category(source)
        return Labels(category: category, focus: includedFocusID != nil)
    }

    mutating func setNote(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        note = trimmed.isEmpty ? nil : trimmed
    }

    mutating func forgetTitle(_ prefs: Preferences) {
        guard source.title != nil else { return }
        // Retain the classification without retaining text from expired pages.
        predicted = predicted ?? Classifier.category(source)
        for rule in prefs.rules where rule.field == .title && rule.matches(source) {
            archived.category = rule.labels.category ?? archived.category
        }
        source.title = nil
    }
}

enum Classifier {
    static let apps: [(Category, Set<String>)] = [
        (.building, ["xcode","terminal","iterm","iterm2","visual studio code","code","cursor","codex","zed","warp","ghostty","sublime text","docker desktop","intellij idea","pycharm","android studio","github desktop"]),
        (.learning, ["books","kindle","preview","anki","chatgpt","claude","zotero","dictionary","perplexity"]),
        (.creating, ["figma","sketch","adobe photoshop","adobe illustrator","canva","pages","notes","obsidian","bear","ia writer","ulysses","microsoft word","keynote","final cut pro","logic pro"]),
        (.communication, ["zoom","zoom.us","microsoft teams","facetime","slack","discord","mail","messages","telegram","whatsapp","signal","microsoft outlook","superhuman"]),
        (.planning, ["calendar","reminders","finder","system settings","things","things3","notion","linear","numbers","microsoft excel","todoist","fantastical"]),
        (.entertainment, ["music","tv","podcasts","spotify","vlc","iina","steam"])
    ]
    static let domains: [(Category, [String])] = [
        (.building, ["github.com","gitlab.com","bitbucket.org","stackoverflow.com","vercel.com","localhost","127.0.0.1","replit.com","developer.apple.com","developer.mozilla.org","cloudflare.com","npmjs.com"]),
        (.learning, ["wikipedia.org","medium.com","substack.com","arxiv.org","coursera.org","khanacademy.org","udemy.com","edx.org","chatgpt.com","claude.ai","perplexity.ai","scholar.google.com","gemini.google.com"]),
        (.communication, ["mail.google.com","meet.google.com","outlook.live.com","outlook.office.com","slack.com","discord.com","zoom.us","web.whatsapp.com","teams.microsoft.com"]),
        (.creating, ["figma.com","canva.com","docs.google.com","overleaf.com","framer.com"]),
        (.planning, ["calendar.google.com","notion.so","notion.site","linear.app","asana.com","trello.com","airtable.com"]),
        (.entertainment, ["youtube.com","youtu.be","netflix.com","spotify.com","twitch.tv","hulu.com","disneyplus.com","primevideo.com","vimeo.com"]),
        (.social, ["x.com","twitter.com","reddit.com","instagram.com","facebook.com","tiktok.com","linkedin.com","bsky.app","threads.net","threads.com","news.ycombinator.com"])
    ]

    static func category(_ source: Source) -> Category {
        if source.domain != nil {
            let title = source.title?.lowercased() ?? ""
            if source.matchesDomain("youtube.com") && title.contains("shorts") { return .social }
            if ["tutorial","how to ","lecture","course:","documentation","guide to ","masterclass"].contains(where: title.contains) {
                return .learning
            }
            return domains.first { $0.1.contains(where: source.matchesDomain) }?.0 ?? .other
        }
        return apps.first { $0.1.contains(source.app.lowercased()) }?.0 ?? .other
    }

    static func needsPrediction(_ session: Session, _ prefs: Preferences) -> Bool {
        guard prefs.modelEnabled, session.source.title != nil, session.predicted == nil,
              session.edits.category == nil,
              !prefs.rules.contains(where: { $0.labels.category != nil && $0.matches(session.source) }) else { return false }
        let category = category(session.source)
        return category == .other || (category == .entertainment && session.source.matchesDomain("youtube.com"))
    }
}
