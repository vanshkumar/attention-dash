import AppKit
import CoreGraphics

enum ChromeResult: Equatable {
    case normal(Source), hidden, denied, unavailable

    static func failure(_ number: Int?) -> ChromeResult {
        number == -1743 ? .denied : .unavailable
    }

    static func decode(_ values: [String], saveTitle: Bool) -> ChromeResult {
        // Check that we sampled the same focused window and tab throughout.
        guard values.count == 7, values[0] == "normal",
              !values[1].isEmpty, values[1] == values[3],
              !values[2].isEmpty, values[2] == values[4] else { return .hidden }
        return .normal(Source.web(url: values[5], title: values[6], saveTitle: saveTitle))
    }
}

@MainActor
final class ChromeReader {
    // Use stable window and tab IDs, then verify focus again after reading. Never
    // ask for a URL or title until the selected window is known to be normal.
    static let scriptText = """
    with timeout of 2 seconds
        tell application id "com.google.Chrome"
            if not running then return {"skip"}
            if not frontmost then return {"skip"}
            if (count of windows) = 0 then return {"skip"}
            set winID to id of front window
            set w to window id winID
            if (mode of w is not "normal") or (minimized of w) or (not visible of w) then return {"skip"}
            set t to active tab of w
            set tabID to id of t
            set pageURL to URL of t
            set pageTitle to title of t
            if not frontmost then return {"skip"}
            if (mode of w is not "normal") or (URL of t is not pageURL) then return {"skip"}
            set finalTab to id of active tab of w
            set finalWindow to id of front window
            return {"normal", winID as text, tabID as text, finalWindow as text, finalTab as text, pageURL, pageTitle}
        end tell
    end timeout
    """
    private lazy var script = NSAppleScript(source: Self.scriptText)
    private(set) var denied = false
    func retry() { denied = false }

    func read(saveTitle: Bool) -> ChromeResult {
        guard !denied else { return .denied }
        var error: NSDictionary?
        guard let value = script?.executeAndReturnError(&error), error == nil else {
            let failure = ChromeResult.failure(error?[NSAppleScript.errorNumber] as? Int)
            denied = failure == .denied
            return failure
        }
        guard value.numberOfItems == 7 else { return .hidden }
        return ChromeResult.decode((1...7).map { value.atIndex($0)?.stringValue ?? "" }, saveTitle: saveTitle)
    }
}

@MainActor
final class Monitor: NSObject {
    private let chrome = ChromeReader()
    private let workspace = NSWorkspace.shared
    private var timer: Timer?
    private var sleeping = false
    private var displayOff = false
    private var inactive = false
    private var locked = false
    private var reading = false
    private var sampleNumber = 0
    var preferences: () -> Preferences = { Preferences() }
    var onSample: (Source?, Date, TimeInterval) -> Void = { _, _, _ in }
    var onChromeStatus: (String?) -> Void = { _ in }
    var onDayChange: () -> Void = {}
    var onSuspend: () -> Void = {}

    func start() {
        let center = workspace.notificationCenter
        for event in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.willSleepNotification,
                      NSWorkspace.didWakeNotification, NSWorkspace.screensDidSleepNotification,
                      NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidResignActiveNotification,
                      NSWorkspace.sessionDidBecomeActiveNotification] {
            center.addObserver(self, selector: #selector(event(_:)), name: event, object: nil)
        }
        for event in [Notification.Name.NSApplicationProtectedDataWillBecomeUnavailable,
                      Notification.Name.NSApplicationProtectedDataDidBecomeAvailable, NSApplication.willTerminateNotification,
                      NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification,
                      NSNotification.Name.NSCalendarDayChanged, NSNotification.Name.NSSystemTimeZoneDidChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(event(_:)), name: event, object: nil)
        }
        // Supplemental lock hints. Workspace lifecycle and inactivity remain independent safeguards.
        for name in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked"] {
            DistributedNotificationCenter.default().addObserver(self, selector: #selector(event(_:)),
                                                               name: .init(name), object: nil)
        }
        let clock = Timer(timeInterval: 5, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        clock.tolerance = 0.35
        RunLoop.main.add(clock, forMode: .common)
        timer = clock
        tick()
    }

    @objc private func event(_ note: Notification) {
        switch note.name {
        case NSWorkspace.willSleepNotification:
            sleeping = true
            suspend()
            return
        case NSWorkspace.didWakeNotification: sleeping = false
        case NSWorkspace.screensDidSleepNotification: displayOff = true
        case NSWorkspace.screensDidWakeNotification: displayOff = false
        case NSWorkspace.sessionDidResignActiveNotification:
            inactive = true
            suspend()
            return
        case NSWorkspace.sessionDidBecomeActiveNotification: inactive = false
        case .init("com.apple.screenIsLocked"):
            locked = true
            suspend()
            return
        case .init("com.apple.screenIsUnlocked"): locked = false
        case NSApplication.didResignActiveNotification:
            // The workspace activation can arrive while the dashboard is still active.
            // Sample again once AppKit has finished handing off the foreground.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.tick() }
            return
        case NSApplication.willTerminateNotification:
            timer?.invalidate()
            suspend()
            return
        case .NSCalendarDayChanged, .NSSystemTimeZoneDidChange: onDayChange()
        case Notification.Name.NSApplicationProtectedDataWillBecomeUnavailable:
            suspend()
            return
        default: break
        }
        tick()
    }

    private func suspend() {
        sampleNumber += 1
        onSample(nil, Date(), 0)
        onSuspend()
    }

    func retryChrome() {
        chrome.retry()
        onChromeStatus(nil)
        tick()
    }

    var available: Bool {
        !sleeping && !displayOff && !inactive && !locked && NSApp.isProtectedDataAvailable
    }

    @objc func tick() {
        sampleNumber += 1
        let prefs = preferences()
        let now = Date()
        guard !prefs.paused, available, !NSApp.isActive else { onSample(nil, now, 0); return }
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .init(rawValue: ~0)!)
        guard idle < Double(prefs.idleMinutes * 60), let app = workspace.frontmostApplication,
              let bundle = app.bundleIdentifier, bundle != Bundle.main.bundleIdentifier,
              !["com.apple.loginwindow","com.apple.ScreenSaver.Engine","com.apple.ScreenSaver.Engine.legacy"].contains(bundle) else {
            onSample(nil, now, idle)
            return
        }
        let source = Source(bundle: bundle, app: app.localizedName ?? bundle)
        guard !prefs.excludes(source) else { onSample(nil, now, idle); return }
        guard bundle == Source.chrome else { onSample(source, now, idle); return }
        guard !reading else { return }
        reading = true
        defer { reading = false }
        // An Apple event can run a nested event loop. A newer sample (including
        // a focus toggle) must supersede the earlier Chrome observation.
        let request = sampleNumber
        let result = chrome.read(saveTitle: prefs.retentionDays > 0)
        guard request == sampleNumber, available, workspace.frontmostApplication?.processIdentifier == app.processIdentifier,
              Date().timeIntervalSince(now) < 4 else { return }
        switch result {
        case .normal(let page):
            onChromeStatus(nil)
            onSample(page, now, idle)
        case .hidden:
            onChromeStatus(nil)
            onSample(nil, now, idle)
        case .denied:
            onChromeStatus("Chrome is excluded until you allow Automation in System Settings → Privacy & Security → Automation.")
            onSample(nil, now, idle)
        case .unavailable:
            onChromeStatus("Chrome did not respond. Site tracking will retry automatically.")
            onSample(nil, now, idle)
        }
    }
}
