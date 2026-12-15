# Attention Dash

A menu bar app that shows where your Mac time went. Open it whenever you want a look back. Built with SwiftUI, AppKit, Core Graphics, SQLite and optional Apple Foundation Models. No third-party packages or accounts are required.

![Attention Dash overview with the in-memory sample week](Docs/Overview.png)

## Looking back

Click the **Attention Dash** icon in the menu bar to open the dashboard or bring it to the front. While the window is open, you can switch back with **⌘Tab** or the Dock. Close it with **⌘W** to return to menu bar only. Tracking continues in the background.

Right-click or Control-click the icon to start or stop focus, pause or resume tracking, or quit. **Today’s timeline** shows today’s activity. **Review last week** opens the last complete Monday–Sunday week. Turn on **Settings → Launch at login** to start automatically.

In **Settings (⌘5) → Appearance**, choose **Dark** or **Light** for Attention Dash. The default, **System**, follows macOS.

**Overview** shows active time, focus, and the week by day, activity and app. Click the date to jump to another week. Hover over a day for its breakdown or an activity for its daily share. Click a day to open it in Timeline. Click an activity, app or site to see its sessions for the week. **All** lists the remaining apps and sites.

- **Last focus block** opens the most recent block with its apps, sites and available titles. On weeks without focus blocks, **Recent activity** opens the latest visit lasting at least a minute or carrying an existing note.
- **Compare** shows prior totals and rust markers when both periods have activity. The current week compares through the same weekday and local time last week. Older weeks compare all seven days.
- **Copy week** copies a short Markdown summary with dates, recorded time, focus time and up to three leading activities. Apps, sites, titles and notes stay out. Nothing is written to your vault.

## Reviewing a day

**Timeline** opens on the latest active day of the selected week. The seven dates show each day's recorded time. Choose a date there, click the date range to jump to another day, or use **Today** and **Yesterday**. The arrows step between weeks.

![Daily Timeline with hourly activity, focus, activities and apps in the sample week](Docs/Timeline.png)

- Each bar shows the active time in that hour. The teal portion is time in a focus session you started. Hover over a bar to preview that hour's activities and apps. Click to keep the hour selected.
- Hover over an activity, app or site to see when you used it. Select an activity to see which apps and sites made up that time, or select an app or site to see its activities. Each selection replaces the last. Click the selection again or use **×** to return to the full day.
- **Copy day** copies a short Markdown summary for the full date, even with a chart selection. It follows the same privacy rules as **Copy week**.
- **Sessions** opens a searchable list for the day or the selected hour, activity, app or site. Choose **Day view** to return to the charts.

## Starting a focus session

Press **⌥⇧⌘F** (Option–Shift–Command–F) from any app to start focus. Press it again to stop. **Focus** appears in the menu bar while the session is on. The shortcut works with the dashboard closed while Attention Dash is running and tracking. The menu bar and dashboard also have **Start focus** and **Stop focus** buttons. If macOS can’t register the shortcut, the menu and Settings show it as unavailable.

Only sessions you start count toward focus time, including in past weeks. All recorded time between presses counts as one block, even for short sessions. For example, switching between Calendar, Obsidian and a personal site during an annual review keeps the block together. Each app keeps its category. Time outside focus still appears in active time and Timeline.

Idle time beyond the threshold, excluded apps, private windows and Attention Dash itself stay unrecorded. A session with no recorded time leaves no block. Pausing tracking, quitting, a detected lock, switching users or system sleep ends focus. It stays off on return.

[Focus](Docs/Focus.png) shows your blocks and focus time by hour. Click an hour, block or time of day for its visits and focus time. Time-of-day filters divide each local day at noon and 5 pm.

In **Timeline → Sessions**, a crosshair marks visits that count toward focus. To exclude a visit from a block or restore it, click the visit and toggle **Count toward this focus session**.

## Finding or correcting a session

In **Timeline → Sessions**, filter by day, time of day, activity and search text. Filters survive tab changes. **Clear** shows all sessions for the week. Durations reflect the visible part of each visit. An overnight session appears under each date and counts once. Click a session to correct its category, create a rule or delete the session. Edits apply to the entire session.

**Settings → Classification rules** previews matches, time and how many sessions would change in the selected week. Saving applies the category across all weeks. Newer rules win and individual edits take priority. Match an app or bundle ID, a hostname including subdomains, or words in a retained title.

Older notes remain searchable and can be edited or cleared on the original session. Earlier ratings and eligibility labels have no effect on focus time. An older rule without a category appears as inactive.

**Settings → Explore a sample week** opens an in-memory example. Choose **My data** to discard sample edits. Live tracking continues unless paused.

Use **⌘1–3** for Overview, Timeline and Focus, **⌘4** for rules, **⌘5** for Settings, and **⌘[** and **⌘]** to move between weeks. **⌘T** opens today from the live Overview or Timeline. **⌘F** focuses Timeline search.

Hover over Dash for a wink, or click for a hop. The app respects Reduce Motion.

## Privacy and accuracy

Recording starts with the first launch. The app observes the foreground application and elapsed time since input. It does not read keystrokes, record screen contents or import browsing history. It excludes itself and stops at the idle threshold (five minutes by default), on sleep, on detected lock or session change, and while paused. Lock hints are best effort. Long passive sessions can be undercounted. Adjust the idle threshold in Settings for future reading, videos or calls. Untracked intervals stay blank. Manual time entry has been removed. Existing manual sessions are preserved.

When Chrome first becomes active, allow the macOS Automation request to include sites. If denied, Chrome is skipped because the app cannot reliably identify private windows. You can grant access later in **System Settings → Privacy & Security → Automation → Attention Dash**, then choose **Retry Automation** in the app and switch to Chrome. No browser extension or JavaScript access is needed. The tracker samples the active tab about every five seconds, so brief visits may be missed. Incognito, minimized windows and inconsistent samples are skipped. Internal pages are counted as Chrome without a site or title.

The app derives a hostname from web addresses and discards paths, query strings and fragments. Tab titles can contain private information such as document names or search terms. They are saved for 30 days by default, pruned on launch and day changes, and can be disabled. Changing retention to a shorter period removes older titles immediately. Your notes, explicit title rules and manual labels persist independently of title retention. Removing a title can change which rules apply. Deleting a session also deletes its note. App and domain exclusions affect future observations. **Delete history** clears all sessions while preserving rules and settings.

Activity and preferences reside in a standard SQLite file at `~/Library/Application Support/Attention Dash/activity.sqlite3`. The directory is private to your Mac user. The database has no additional encryption layer. The tracker has no server, sync service or analytics. Optional title classification uses the on-device language model when available, with built-in rules as fallback. The model suggests activity categories only.

## Build and test

Use macOS 26 or later with Xcode and the macOS SDK installed. This project was verified on Apple silicon with Xcode 27.2. From the repository root, run the following commands.

```sh
Scripts/swift test
Scripts/package-app
open "dist/Attention Dash.app"
```

The package script uses a local ad hoc signature by default. Use the SIGN_IDENTITY environment variable to select a local signing identity. Changing the build or signature can require a fresh Automation grant. Quit the running app before replacing it. Run the app bundle for normal use, since a bare SwiftPM executable lacks the Automation usage description and login item metadata.

To try a standalone sample without starting the tracker, quit any existing instance first and run `open "dist/Attention Dash.app" --args --demo`.

## Verification

Automated tests exercise foreground transitions, pauses, idle boundaries, gaps, private and stale Chrome results, permission errors, script compilation, session overrides, persistence, deletion, focus calculations, local midnight, week boundaries, daylight saving time, chart scales, time-of-day drilldowns, comparisons, rule previews, note persistence, legacy records and Markdown privacy. Clipboard tests use a separate pasteboard. They do not control your browser.

For a live check, compare a timed switch between two foreground apps and two normal Chrome windows with Timeline, then try an Incognito window, lock/unlock and sleep/wake. Confirm that private intervals and suspended periods are absent. Check the following week for unexpected gaps or misclassifications. The read-only `Scripts/review-week` command prints aggregate counts covering the last seven days and process statistics without exposing titles, domains or individual activity. A gap may simply be time away from the computer. Overrides only indicate corrections you made. CPU time gives a rough indication of resource use. Direct battery impact requires separate observation.
