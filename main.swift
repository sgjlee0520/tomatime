// Tomatime: menu-bar tomato focus timer. Build, install, run: ./tools/run-local.sh [--fast]
// --fast makes every "minute" one second, for testing.
import AppKit
import IOKit.pwr_mgt
import ServiceManagement

struct Tier { let name: String; let minutes: Double; let color: NSColor }

let tiers = [
    Tier(name: "Green", minutes: 20, color: NSColor(srgbRed: 0.45, green: 0.78, blue: 0.25, alpha: 1)),
    Tier(name: "Red", minutes: 25, color: NSColor(srgbRed: 0.90, green: 0.20, blue: 0.15, alpha: 1)),
    Tier(name: "Golden", minutes: 45, color: NSColor(srgbRed: 1.00, green: 0.76, blue: 0.10, alpha: 1)),
    Tier(name: "Diamond", minutes: 60, color: NSColor(srgbRed: 0.55, green: 0.88, blue: 1.00, alpha: 1)),
]
// The four tomatoes stop at an hour; a typed length (solo or group) and "1 more minute" may go up to 8 hours,
// which is also as long as an iPhone Live Activity can stay up.
let maxFocusMinutes = 480.0

// A tomato of any length: a typed one takes the color of the biggest of the four it reaches (30 min = red, 50 = golden).
func tomatoTier(_ name: String, _ minutes: Double) -> Tier {
    Tier(name: name, minutes: minutes,
         color: tiers.first { $0.name == name }?.color ?? tiers.last { $0.minutes <= minutes }?.color ?? tiers[0].color)
}

// Solo Exam mode on this Mac: which tomato of the plan is on (GroupRules: the plan; a group's is its session's).
struct ExamRun { var plan: [Double]; var block = 0 }
// The red screen during Exam mode: its break has already started, or it's all done. Nothing to choose.
typealias ExamScreen = (title: String, sub: String, ok: String, okAction: Selector, leave: String?)
let unit: Double = CommandLine.arguments.contains("--fast") ? 1 : 60  // seconds per "minute"

// Tomato minutes: focus seconds per local day, e.g. ["2026-11-8": 4500]. --fast and --emulator keep a separate tally.
let statsKey = unit == 60 && !useEmulator ? "focusSeconds" : "focusSecondsFast"


// iCloud sync (real minutes only): each Mac publishes its own tally under its own key and totals add
// them up, so two Macs never overwrite each other. Needs an Apple-signed build; elsewhere it does nothing.
let cloud = NSUbiquitousKeyValueStore.default
let syncs = unit == 60 && !useEmulator
let deviceKey: String = {
    let id = UserDefaults.standard.string(forKey: "deviceID") ?? UUID().uuidString
    UserDefaults.standard.set(id, forKey: "deviceID")
    return "focus-" + id
}()

func localTally() -> [String: Double] { UserDefaults.standard.dictionary(forKey: statsKey) as? [String: Double] ?? [:] }

// This Mac's seconds per day plus every other Mac's from iCloud.
func tally() -> [String: Double] {
    var all = localTally()
    guard syncs else { return all }
    for (key, value) in cloud.dictionaryRepresentation where key.hasPrefix("focus-") && key != deviceKey {
        for (day, secs) in value as? [String: Double] ?? [:] { all[day, default: 0] += secs }
    }
    return all
}

func pushToCloud() { if syncs { cloud.set(localTally(), forKey: deviceKey) } }

func mins(_ secs: Double?) -> Int { wholeMinutes(secs ?? 0) }

func todayText() -> String {
    let m = mins(tally()[dayKey()])
    return "\(m) tomato minute\(m == 1 ? "" : "s") today"
}

func hm(_ m: Int) -> String { m < 60 ? "\(m)m" : m % 60 == 0 ? "\(m / 60)h" : "\(m / 60)h \(m % 60)m" }

// "Tomato intensity": one month, each day shaded by its tomato minutes (one hue: faint = little, deep = a lot).
// With groups, a tab per group shows everyone's minutes added up, and this week's ranking below.
final class CalendarView: NSView {
    static let steps: [(from: Int, label: String)] = [(0, "0"), (1, "1m"), (25, "25m"), (60, "1h"), (120, "2h"), (240, "4h+")]
    static let alphas: [CGFloat] = [0, 0.2, 0.4, 0.6, 0.8, 1]
    let cal = Calendar.current
    let cell = NSSize(width: 60, height: 50), gap: CGFloat = 4, pad: CGFloat = 20
    var month = Date()  // any day in the month shown
    // ponytail: one segment per group; very many groups or long names overflow the 484-pt window
    let tabs = NSSegmentedControl(labels: ["Me"], trackingMode: .selectOne, target: nil, action: nil)
    var arrows: [NSButton] = []
    var groups: [TomatoGroup] = []
    var me: String?
    var groupID: String?  // nil = Me
    var group: TomatoGroup? { groups.first { $0.id == groupID } }
    var picked: Date?  // a day clicked on a group tab: its people show below instead of this week's ranking
    var y0: CGFloat { tabs.isHidden ? pad : pad + 36 }  // where the month title starts
    override var isFlipped: Bool { true }

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 7 * 60 + 6 * 4 + 40, height: 520))
        for (title, step) in [("‹", -1), ("›", 1)] {
            let b = NSButton(title: title, target: self, action: #selector(shift))
            b.tag = step
            b.frame = NSRect(x: step < 0 ? pad : bounds.width - pad - 40, y: pad, width: 40, height: 28)
            b.setAccessibilityLabel(step < 0 ? "Previous month" : "Next month")
            arrows.append(b)
            addSubview(b)
        }
        tabs.target = self
        tabs.action = #selector(pickTab)
        tabs.isHidden = true
        addSubview(tabs)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
    }
    required init?(coder: NSCoder) { fatalError() }

    @objc func shift(_ b: NSButton) {
        month = cal.date(byAdding: .month, value: b.tag, to: month)!
        picked = nil
        needsDisplay = true
    }

    // Tabs: Me + each group (none without groups). A tab whose group is gone falls back to Me.
    func setGroups(_ groups: [TomatoGroup], me: String?) {
        self.groups = groups
        self.me = me
        if group == nil { groupID = nil }
        let labels = ["Me"] + groups.map(\.name)
        tabs.segmentCount = labels.count
        for (i, label) in labels.enumerated() { tabs.setLabel(label, forSegment: i); tabs.setWidth(0, forSegment: i) }
        tabs.selectedSegment = groups.firstIndex { $0.id == groupID }.map { $0 + 1 } ?? 0
        tabs.isHidden = groups.isEmpty
        tabs.sizeToFit()
        tabs.frame.origin = NSPoint(x: (bounds.width - tabs.frame.width) / 2, y: pad)
        arrows.forEach { $0.frame.origin.y = y0 }
        fit()
        needsDisplay = true
    }

    @objc func pickTab() {
        groupID = tabs.selectedSegment == 0 ? nil : groups[tabs.selectedSegment - 1].id
        picked = nil
        fit()
        needsDisplay = true
    }

    // The month, plus the ranking rows on a group tab. The window keeps its top edge.
    func fit() {
        let h = y0 + 500 + (group.map { 60 + CGFloat($0.members.count) * 22 } ?? 0)
        guard h != frame.height else { return }
        setFrameSize(NSSize(width: frame.width, height: h))
        guard let w = window else { return }
        var f = w.frameRect(forContentRect: NSRect(origin: .zero, size: frame.size))
        f.origin = NSPoint(x: w.frame.minX, y: w.frame.maxY - f.height)
        w.setFrame(f, display: true)
    }

    func text(_ s: String, _ p: NSPoint, _ size: CGFloat, _ color: NSColor = .labelColor,
              weight: NSFont.Weight = .regular, centered: Bool = true, right: Bool = false) {
        let a: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color]
        let w = (s as NSString).size(withAttributes: a).width
        let dx = right ? w : centered ? w / 2 : 0
        (s as NSString).draw(at: NSPoint(x: p.x - dx, y: p.y), withAttributes: a)
    }

    // The days of the month shown, and each one's square.
    func squares() -> [(day: Date, rect: NSRect)] {
        let first = cal.dateInterval(of: .month, for: month)!.start
        let offset = (cal.component(.weekday, from: first) - cal.firstWeekday + 7) % 7
        return cal.range(of: .day, in: .month, for: first)!.map { d in
            let slot = offset + d - 1
            return (cal.date(byAdding: .day, value: d - 1, to: first)!,
                    NSRect(x: pad + CGFloat(slot % 7) * (cell.width + gap), y: y0 + 84 + CGFloat(slot / 7) * (cell.height + gap),
                           width: cell.width, height: cell.height))
        }
    }

    // Group tab: click a day for each person's time that day; click it again for this week's ranking.
    override func mouseDown(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        guard group != nil, let day = squares().first(where: { $0.rect.contains(p) })?.day else { return }
        picked = picked == day ? nil : day
        needsDisplay = true
    }

    override func draw(_: NSRect) {
        let first = cal.dateInterval(of: .month, for: month)!.start
        let all = squares(), days = all.map(\.day)
        let g = group
        let minutes: [Int]
        if let g {
            minutes = groupDayMinutes(g, days: days)
        } else {
            let all = tally()
            minutes = days.map { mins(all[dayKey($0)]) }
        }
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("MMMM yyyy")
        let sum = hm(minutes.reduce(0, +))
        let title = f.string(from: first), total = g == nil ? "\(sum) of tomatoes this month" : "group total \(sum) this month"
        text(title, NSPoint(x: bounds.midX, y: y0), 18, weight: .semibold)
        text(total, NSPoint(x: bounds.midX, y: y0 + 26), 12, .secondaryLabelColor)

        let top = y0 + 64, stride = cell.width + gap
        for col in 0..<7 {
            let symbol = cal.shortWeekdaySymbols[(col + cal.firstWeekday - 1) % 7]
            text(symbol, NSPoint(x: pad + CGFloat(col) * stride + cell.width / 2, y: top), 11, .secondaryLabelColor)
        }
        for (i, (day, r)) in all.enumerated() {
            let box = NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6)
            let level = Self.steps.lastIndex { minutes[i] >= $0.from }!
            (level == 0 ? NSColor.quaternaryLabelColor : NSColor.systemRed.withAlphaComponent(Self.alphas[level])).setFill()
            box.fill()
            if cal.isDateInToday(day) || day == picked {
                (day == picked ? NSColor.controlAccentColor : .labelColor).setStroke()
                box.lineWidth = day == picked ? 3 : 2
                box.stroke()
            }
            text("\(i + 1)", NSPoint(x: r.minX + 6, y: r.minY + 4), 11, level >= 3 ? .white : .secondaryLabelColor, centered: false)
            if minutes[i] > 0 {
                text(hm(minutes[i]), NSPoint(x: r.midX, y: r.maxY - 20), 12, level >= 3 ? .white : .labelColor, weight: .semibold)
            }
        }

        // Legend: the six shades and where each starts.
        let ly = top + 20 + 6 * (cell.height + gap) + 6
        text("Tomato intensity (minutes per day)", NSPoint(x: bounds.midX, y: ly), 11, .secondaryLabelColor)
        for (i, step) in Self.steps.enumerated() {
            let r = NSRect(x: bounds.midX - 140 + CGFloat(i) * 48, y: ly + 20, width: 40, height: 14)
            (i == 0 ? NSColor.quaternaryLabelColor : NSColor.systemRed.withAlphaComponent(Self.alphas[i])).setFill()
            NSBezierPath(roundedRect: r, xRadius: 4, yRadius: 4).fill()
            text(step.label, NSPoint(x: r.midX, y: r.maxY + 3), 10, .secondaryLabelColor)
        }

        // Group tab: this week's ranking (week start per this Mac's settings), "You" for me.
        var ranked: [String] = [], section = ""
        if var g {
            g.members = g.members.map { var m = $0; if m.uid == me { m.name = "You" }; return m }
            let ry = ly + 62
            let rows = picked.map { dayRanking(g, day: $0) } ?? weeklyRanking(g, now: Date(), calendar: cal)
            section = picked?.formatted(.dateTime.weekday(.wide).month(.wide).day()) ?? "This week"
            text(section, NSPoint(x: bounds.midX, y: ry), 13, weight: .semibold)
            text(picked == nil ? "Click a day to see each person's time" : "Click the day again for this week",
                 NSPoint(x: bounds.midX, y: ry + 28 + CGFloat(rows.count) * 22), 11, .secondaryLabelColor)
            for (i, row) in rows.enumerated() {
                let y = ry + 24 + CGFloat(i) * 22
                let place = i < 3 ? ["🥇", "🥈", "🥉"][i] : "\(i + 1)."
                text("\(place)  \(row.name)", NSPoint(x: bounds.midX - 120, y: y), 13, centered: false)
                text(hm(row.minutes), NSPoint(x: bounds.midX + 120, y: y), 13, weight: .semibold, right: true)
                ranked.append("\(i + 1). \(row.name) \(hm(row.minutes))")
            }
        }

        let busy = zip(days, minutes).filter { $0.1 > 0 }.map { "\(cal.component(.day, from: $0.0)): \(hm($0.1))" }
        setAccessibilityLabel("\(g.map { "\($0.name), " } ?? "")\(title), \(total). "
            + (busy.isEmpty ? "No tomato minutes yet." : busy.joined(separator: ", "))
            + (ranked.isEmpty ? "" : ". \(section): " + ranked.joined(separator: ", ")))
    }
}

func tomato(_ color: NSColor, size s: CGFloat) -> NSImage {
    NSImage(size: NSSize(width: s, height: s), flipped: false) { _ in
        color.setFill()
        NSBezierPath(ovalIn: NSRect(x: s * 0.06, y: s * 0.04, width: s * 0.88, height: s * 0.76)).fill()
        NSColor(srgbRed: 0.10, green: 0.45, blue: 0.15, alpha: 1).setFill()  // leaf
        NSBezierPath(ovalIn: NSRect(x: s * 0.30, y: s * 0.68, width: s * 0.40, height: s * 0.22)).fill()
        NSColor.white.withAlphaComponent(0.6).setFill()  // shine
        NSBezierPath(ovalIn: NSRect(x: s * 0.22, y: s * 0.42, width: s * 0.16, height: s * 0.16)).fill()
        return true
    }
}

// Non-activating panel: takes keyboard focus (Return picks the default button) without
// needing macOS to bring this menu-bar app to the front, which it may refuse.
final class OverlayWindow: NSPanel {
    override var canBecomeKey: Bool { true }  // borderless windows refuse key by default
    var onDigit: ((Int) -> Void)?  // the tomato-done screen: 1-9 = that many more minutes
    override func keyDown(with e: NSEvent) {
        if let onDigit, let n = e.charactersIgnoringModifiers.flatMap(Int.init), (1...9).contains(n) { onDigit(n) }
        else { super.keyDown(with: e) }
    }
}

@MainActor final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let toggleItem = NSMenuItem(title: "Start", action: #selector(toggle), keyEquivalent: "")
    let loginItem = NSMenuItem(title: "Open at Login", action: #selector(toggleLogin), keyEquivalent: "")
    let todayItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")  // no action = shown as info
    // Two looks: the War Room Version (big countdown numbers, pulsing red screen) and the Cutesy Version
    // (no countdown numbers, a cute waterfall when time's up).
    let warRoomItem = NSMenuItem(title: "War Room Version", action: #selector(pickLook), keyEquivalent: "")
    let cutesyItem = NSMenuItem(title: "Cutesy Version", action: #selector(pickLook), keyEquivalent: "")
    // Off by default: when a break ends (solo or Exam mode; a group break has its countdown), a "Break's over!"
    // screen like the time's-up one (red or waterfall) asks "Are you ready?"; the next tomato starts at "Yes".
    let breakScreenItem = NSMenuItem(title: "Time's Up Screen After Breaks Too", action: #selector(toggleBreakScreen), keyEquivalent: "")
    var breakScreen: Bool { UserDefaults.standard.bool(forKey: "breakScreen") }
    var gentle: Bool { UserDefaults.standard.bool(forKey: "cutesy") || CommandLine.arguments.contains("--cutesy-demo") }
    var lastCount = Date()  // when focus time was last added to today's tally
    let calendarView = CalendarView()
    var calendarWindow: NSWindow?
    var tierItems: [NSMenuItem] = []
    let customItem = NSMenuItem(title: "Custom tomato…", action: #selector(customTomato), keyEquivalent: "")
    var tierIndex = min(UserDefaults.standard.object(forKey: "tier") as? Int ?? 1, tiers.count - 1)
    var custom: Tier?  // typed-in length; picking a tier clears it
    var exam: ExamRun?
    let examItem = NSMenuItem(title: examName, action: nil, keyEquivalent: "")
    let examStartItem = NSMenuItem(title: "Start", action: #selector(examTapped), keyEquivalent: "")
    var tier: Tier {
        group.tier ?? exam.map { tomatoTier(tomatoName($0.plan[2 * $0.block]), $0.plan[2 * $0.block]) } ?? custom ?? tiers[tierIndex]
    }
    var onBreak = false
    var autoNext = false  // start the next focus session when this break ends
    var focused = 0.0   // minutes in this focus session, "1 more minute"s included
    var left = 0.0      // seconds remaining while paused
    var end: Date?      // set while running; wall-clock, so sleep doesn't drift it
    var timer: Timer?
    // While a tomato or break runs the Mac doesn't idle-sleep, so its end rings on time (breaks are when people walk away).
    var awake: NSObjectProtocol?
    var screenOn: IOPMAssertionID = 0  // the time's-up screen turns a dark display back on
    var overlays: [NSWindow] = []
    var groupsOn = false  // Firebase configured (plist bundled, or --emulator)
    var countdown: Countdown?
    var rest: RestCountdown?
    var group = GroupPlay()  // Groups/GroupsUI.swift
    var breakMinutes = 0.0   // length of the current break
    var shared: TimerState?  // the shared Mac/iPhone/Watch timer as last written or seen (Groups/TimerSync.swift)
    var applyingRemote = false
    var focusModeOn = false  // the "Tomato" Focus, as this Mac last switched it

    func applicationDidFinishLaunching(_: Notification) {
        groupsOn = configureFirebase()
        if groupsOn { GroupStore.shared.start() }
        if CommandLine.arguments.contains("--smoke") {  // firebase/tools/smoke.sh
            Task { exit(await GroupStore.shared.smoke()) }
            return
        }
        if let i = CommandLine.arguments.firstIndex(of: "--overlay-shots"), i + 1 < CommandLine.arguments.count {
            overlayShots(CommandLine.arguments[i + 1])
            exit(0)
        }
        if CommandLine.arguments.contains("--cutesy-demo") {  // the Cutesy end-of-tomato screen for 20 s, then quit
            focused = 25
            showOverlay()
            DispatchQueue.main.asyncAfter(deadline: .now() + 20) { exit(0) }
            return
        }
        if CommandLine.arguments.contains("--rest-demo") {  // the last minute of a break, then quit
            rest = RestCountdown(endAt: Date() + Double(restCountdownSeconds), last: 1)
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(restCountdownSeconds + 2)) { exit(0) }
            return
        }
        if CommandLine.arguments.contains("--countdown-demo") {  // look at the three countdown screens, then quit
            for (i, mode) in [CountdownMode.invite, .autoJoin, .starter].enumerated() {
                DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 13) {
                    self.countdown?.close()
                    self.countdown = Countdown(title: "Mina started a 🍅 Red tomato · 25 min", mode: mode,
                                               startAt: Date() + 10, onJoin: {}, onSkip: {}, onCancel: {})
                    self.countdown?.setJoinedNames(["Mina", "Alex"], waiting: ["Jun"])
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 39) { exit(0) }
            return
        }
        item.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        item.button?.imagePosition = .imageLeft
        let menu = NSMenu()
        todayItem.image = tomato(tiers[1].color, size: 16)
        menu.addItem(todayItem)
        menu.addItem(NSMenuItem(title: "Tomato Calendar…", action: #selector(showCalendar), keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(toggleItem)
        let breakFirst = NSMenuItem(title: "Start With a Break", action: nil, keyEquivalent: "")
        breakFirst.submenu = NSMenu()
        for (title, action) in [("5 min break, then tomato", #selector(break5ThenNext)), ("10 min break, then tomato", #selector(break10ThenNext))] {
            breakFirst.submenu?.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
        }
        menu.addItem(breakFirst)
        menu.addItem(NSMenuItem(title: "Reset", action: #selector(resetTapped), keyEquivalent: ""))
        menu.addItem(.separator())
        for (i, t) in tiers.enumerated() {
            let mi = NSMenuItem(title: "\(t.name) tomato · \(Int(t.minutes)) min", action: #selector(pickTier), keyEquivalent: "")
            mi.tag = i
            mi.image = tomato(t.color, size: 16)
            tierItems.append(mi)
            menu.addItem(mi)
        }
        menu.addItem(customItem)
        examItem.submenu = NSMenu()
        examItem.submenu?.addItem(examStartItem)
        examItem.submenu?.addItem(NSMenuItem(title: "Change the Plan…", action: #selector(editExam), keyEquivalent: ""))
        examItem.submenu?.items.forEach { $0.target = self }
        menu.addItem(examItem)
        menu.addItem(.separator())
        cutesyItem.tag = 1
        menu.addItem(warRoomItem)
        menu.addItem(cutesyItem)
        menu.addItem(breakScreenItem)
        showLook()
        menu.addItem(.separator())
        menu.addItem(loginItem)
        menu.items.forEach { $0.target = self }
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        menu.delegate = self
        item.menu = menu
        reset()
        NotificationCenter.default.addObserver(self, selector: #selector(cloudChanged),
                                               name: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: cloud)
        cloud.synchronize()
        pushToCloud()
        if groupsOn { startGroups(); store.onTimer = { [weak self] in self?.applyRemote($0) } }
    }

    // Another Mac's minutes arrived (may be posted off the main thread).
    @objc func cloudChanged() {
        DispatchQueue.main.async { self.render() }
    }

    func applicationWillTerminate(_: Notification) {
        countFocus()
        pushToCloud()
        publishMinutes()
        cloud.synchronize()
    }

    func menuWillOpen(_: NSMenu) {
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        rebuildGroupMenu()  // fresh "min left"
    }

    @objc func showCalendar() {
        if calendarWindow == nil {
            let w = NSWindow(contentRect: calendarView.frame, styleMask: [.titled, .closable, .miniaturizable],
                             backing: .buffered, defer: false)
            w.title = "Tomato Calendar"
            w.contentView = calendarView
            w.isReleasedWhenClosed = false
            w.center()
            calendarWindow = w
        }
        if groupsOn { calendarView.setGroups(store.groups, me: store.uid) }
        calendarView.month = Date()
        calendarView.needsDisplay = true
        NSApp.activate()
        calendarWindow?.makeKeyAndOrderFront(nil)
        calendarWindow?.orderFrontRegardless()  // in case macOS declines to bring this menu-bar app forward
    }

    @objc func pickLook(_ sender: NSMenuItem) {
        UserDefaults.standard.set(sender.tag == 1, forKey: "cutesy")
        showLook()
        updateRestCountdown()
    }
    func showLook() {
        warRoomItem.state = gentle ? .off : .on
        cutesyItem.state = gentle ? .on : .off
        breakScreenItem.state = breakScreen ? .on : .off
    }
    @objc func toggleBreakScreen() {
        UserDefaults.standard.set(!breakScreen, forKey: "breakScreen")
        showLook()
    }
    @objc func startFromBreakScreen() {
        closeOverlay()
        if end == nil { run(left) }
    }
    func breakOverScreen() -> ExamScreen {
        ("Break's over!", "Are you ready for a \(tier.name) tomato?", "Yes", #selector(startFromBreakScreen),
         exam == nil ? "Not now" : "Leave Exam mode")
    }

    @objc func toggleLogin() {
        let login = SMAppService.mainApp
        do {
            try login.status == .enabled ? login.unregister() : login.register()
        } catch {
            SMAppService.openSystemSettingsLoginItems()  // e.g. needs approval there
        }
    }

    // Adds focus time since the last count to today's tally. A gap over 5 s means the Mac slept: not counted.
    func countFocus() {
        guard !onBreak, let end else { return }
        let gap = min(Date(), end).timeIntervalSince(lastCount)
        lastCount = Date()
        guard gap > 0, gap < 5 else { return }
        var days = localTally()
        days[dayKey(), default: 0] += gap * 60 / unit
        UserDefaults.standard.set(days, forKey: statsKey)
    }

    func run(_ seconds: Double) {
        left = seconds
        end = Date() + seconds
        lastCount = Date()
        timer?.invalidate()
        timer = Timer(timeInterval: 1, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        RunLoop.main.add(timer!, forMode: .common)  // .common keeps it ticking while the menu is open
        awake = awake ?? ProcessInfo.processInfo.beginActivity(options: .idleSystemSleepDisabled, reason: "A tomato or break is running")
        render()
        publishTimer()
    }

    func stop() {
        timer?.invalidate()
        end = nil
        if let awake { ProcessInfo.processInfo.endActivity(awake) }
        awake = nil
        pushToCloud()  // on pause, finish and reset; not every second
        publishMinutes()
    }

    @objc func toggle() {
        leaveGroupTomato()  // Pause takes only you out of a group tomato
        guard let end else { return run(left) }
        countFocus()
        left = max(0, end.timeIntervalSinceNow)
        stop()
        render()
        publishTimer()
    }

    @objc func tick() {
        countFocus()
        guard let end, end.timeIntervalSinceNow <= 0 else { return render() }
        stop()
        left = 0
        if onBreak {
            NSSound(named: "Hero")?.play()
            let next = autoNext
            let inGroup = group.gid != nil  // a group break ends in the group's own countdown
            exam?.block += 1  // Exam mode: on to its next tomato
            // A break my other Mac or PC started ends there too, and that one says what's next: an "idle" from
            // here could land after its next tomato and stop it.
            applyingRemote = shared.map { $0.by != deviceKey && $0.by.hasPrefix("focus-") } ?? false
            reset()
            applyingRemote = false
            // With the break screen on, even "break, then tomato" waits: the tomato starts at "Yes".
            let ask = !inGroup && breakScreen
            if next && !ask { run(left) }
            if ask { showOverlay(exam: breakOverScreen()) }
        } else {
            NSSound(named: "Glass")?.play()
            render()
            if !examBlockEnded() { showOverlay() }
        }
    }

    // MARK: Exam mode

    var examPlan: [Double] {
        (UserDefaults.standard.array(forKey: "examPlan") as? [Double]).flatMap { $0.count >= 3 ? $0 : nil } ?? recommendedExamPlan
    }

    // Start: the plan's tomatoes and breaks, back to back. While it runs: Stop.
    @objc func examTapped() {
        if exam != nil { return resetTapped() }
        leaveGroupTomato()
        exam = ExamRun(plan: examPlan)
        reset()
        run(left)
    }

    // Type your own plan: tomatoes and breaks in order.
    @objc func editExam() {
        let text = { (plan: [Double]) in plan.map { "\(Int($0))" }.joined(separator: ", ") }
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        field.stringValue = text(examPlan)
        let alert = NSAlert()
        alert.messageText = "Exam mode plan"
        alert.informativeText = "Minutes in order: tomato, break, tomato, break, … ending with a tomato.\nRecommended: \(text(recommendedExamPlan))"
        alert.accessoryView = field
        ["Save", "Use Recommended", "Cancel"].forEach { alert.addButton(withTitle: $0) }
        alert.window.initialFirstResponder = field
        NSApp.activate()
        while true {
            switch alert.runModal() {
            case .alertFirstButtonReturn:
                if let plan = parseExamPlan(field.stringValue) {
                    UserDefaults.standard.set(plan, forKey: "examPlan")
                    return render()
                }
                alert.informativeText = "Type whole minutes from 1 to 480, starting and ending with a tomato, like: 25, 8, 45, 10, 60"
            case .alertSecondButtonReturn:
                UserDefaults.standard.removeObject(forKey: "examPlan")
                return render()
            default: return
            }
        }
    }

    // A tomato of an Exam mode just ended: its break starts by itself (solo) or with the group, and after the
    // last one it's done. False: not in Exam mode (the usual red screen).
    func examBlockEnded() -> Bool {
        let doneScreen = examDoneScreen()
        if let gid = group.gid, let s = store.sessions[gid], s.id == group.sid, !s.plan.isEmpty {
            guard let b = breakAfter(s) else { showOverlay(exam: doneScreen); return true }
            guard joinNextRound(gid, s) else { return false }
            if b * 60 > Double(restCountdownSeconds) {  // a shorter break is all countdown numbers
                showOverlay(exam: examBreakScreen(s.round, examTomatoes(s.plan).count, b, nextTomato(s).minutes))
            }
            return true
        }
        guard let e = exam else { return false }
        guard 2 * e.block + 2 < e.plan.count else {
            exam = nil
            showOverlay(exam: doneScreen)
            return true
        }
        onBreak = true
        autoNext = true
        breakMinutes = e.plan[2 * e.block + 1]
        run(breakMinutes * unit)
        if breakMinutes * unit > Double(restCountdownSeconds) {
            showOverlay(exam: examBreakScreen(e.block + 1, examTomatoes(e.plan).count, breakMinutes, e.plan[2 * e.block + 2]))
        }
        return true
    }

    func examBreakScreen(_ k: Int, _ n: Int, _ b: Double, _ next: Double) -> ExamScreen {
        ("Tomato \(k) of \(n) done!", "\(Int(b)) min break, then a \(Int(next)) min tomato.\n\(examBreakText(b))",
         "OK", #selector(dismissOverlay), "Leave Exam mode")
    }
    func examDoneScreen() -> ExamScreen {
        ("\(examName) done!", "\(todayText()). \(examDoneText)", "Done", #selector(resetTapped), nil)
    }

    // --overlay-shots <folder>: pictures of every red screen, drawn without showing anything (to check the layouts).
    func overlayShots(_ dir: String) {
        let shoot = { (name: String) in
            guard let v = self.overlays.first?.contentView else { return }
            v.layoutSubtreeIfNeeded()
            guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
            v.cacheDisplay(in: v.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
        }
        focused = 25
        showOverlay(); shoot("solo")
        group.gid = "g"; showOverlay(); shoot("group")
        group.gid = nil
        showOverlay(exam: examBreakScreen(1, 4, 8, 60)); shoot("exam-break")
        showOverlay(exam: examBreakScreen(3, 4, 20, 45)); shoot("exam-long-break")
        showOverlay(exam: examDoneScreen()); shoot("exam-done")
        showOverlay(exam: breakOverScreen()); shoot("break-over")
        UserDefaults.standard.set(true, forKey: "cutesy")
        showOverlay(); shoot("cutesy")
        showOverlay(exam: breakOverScreen()); shoot("cutesy-break-over")
        UserDefaults.standard.removeObject(forKey: "cutesy")
    }

    @objc func dismissOverlay() { closeOverlay() }

    @objc func reset() {
        countFocus()
        stop()
        closeOverlay()
        onBreak = false
        autoNext = false
        group.tier = nil
        focused = tier.minutes
        left = tier.minutes * unit
        render()
        publishTimer(idle: true)
    }

    @objc func pickTier(_ sender: NSMenuItem) {
        leaveGroupTomato()
        exam = nil
        tierIndex = sender.tag
        UserDefaults.standard.set(tierIndex, forKey: "tier")
        custom = nil
        reset()
    }

    // Asks for a tomato's length in whole minutes, 1 to 480 (solo and group). nil: cancelled.
    func askMinutes(_ title: String, value: Int? = nil, button: String = "Start") -> Int? {
        let limit = Int(maxFocusMinutes)
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
        field.placeholderString = "Minutes, 1 to \(limit)"
        if let value { field.stringValue = "\(value)" }
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = "How many minutes? Up to \(limit) (\(limit / 60) hours)."
        alert.accessoryView = field
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        NSApp.activate()
        while alert.runModal() == .alertFirstButtonReturn {
            if let m = Int(field.stringValue.trimmingCharacters(in: .whitespaces)), (1...limit).contains(m) { return m }
            alert.informativeText = "Type a whole number from 1 to \(limit)."
        }
        return nil
    }

    // A typed length, started right away. The length repeats after "break, then next session".
    @objc func customTomato() {
        guard let m = askMinutes("Custom tomato", value: custom.map { Int($0.minutes) }) else { return }
        leaveGroupTomato()
        exam = nil
        // the tomato's color is the biggest tier it reaches: 30 min = red, 50 = golden
        custom = tomatoTier("\(m)-min", Double(m))
        reset()
        run(left)
    }

    @objc func break5ThenNext() { startBreak(5, thenNext: true) }
    @objc func break10ThenNext() { startBreak(10, thenNext: true) }
    @objc func break5() { startBreak(5) }
    @objc func break10() { startBreak(10) }

    func startBreak(_ minutes: Double, thenNext: Bool = false) {
        leaveGroupTomato()  // the solo buttons on the red screen
        exam = nil
        closeOverlay()
        onBreak = true
        autoNext = thenNext
        breakMinutes = minutes
        run(minutes * unit)
    }

    @objc func oneMore() { moreMinutes(1) }

    func moreMinutes(_ n: Int) {
        guard focused + Double(n) <= maxFocusMinutes else { return NSSound.beep() }
        leaveGroupTomato()
        exam = nil
        closeOverlay()
        focused += Double(n)
        run(unit * Double(n))
    }

    func render() {
        let secs = max(0, Int((end?.timeIntervalSinceNow ?? left).rounded(.up)))
        item.button?.image = onBreak
            ? NSImage(systemSymbolName: "cup.and.saucer.fill", accessibilityDescription: "Break")
            : tomato(tier.color, size: 16)
        statusTitle(secs > 3600 ? String(format: " %d:%02d:%02d", secs / 3600, secs / 60 % 60, secs % 60)  // past an hour
                                : String(format: " %d:%02d", secs / 60, secs % 60))
        toggleItem.title = end == nil ? "Start" : "Pause"
        todayItem.title = todayText()
        if calendarWindow?.isVisible == true { calendarView.needsDisplay = true }  // keep today's square live
        tierItems.forEach { $0.state = exam == nil && custom == nil && $0.tag == tierIndex ? .on : .off }
        customItem.state = custom == nil || exam != nil ? .off : .on
        examItem.state = exam == nil ? .off : .on
        examItem.title = exam.map { "\(examName) · tomato \($0.block + 1) of \(examTomatoes($0.plan).count)" } ?? examName
        examStartItem.title = exam == nil ? "Start · \(examText(examPlan))" : "Stop Exam mode"
        customItem.title = custom.map { "Custom tomato · \(Int($0.minutes)) min…" } ?? "Custom tomato…"
        customItem.image = tomato(custom?.color ?? .systemGray, size: 16)
        publishStatus()
        updateRestCountdown()
        syncFocusMode()
    }

    // The last minute of a break that starts the next tomato counts down on screen (RestCountdown).
    func updateRestCountdown() {
        let last = group.gid != nil ? countdownSeconds + 1 : 1
        if !gentle, onBreak, autoNext || group.gid != nil, let end, end.timeIntervalSinceNow <= Double(restCountdownSeconds),
           end.timeIntervalSinceNow > Double(last - 1) {
            if rest?.endAt != end {
                rest?.close()
                rest = RestCountdown(endAt: end, last: last)
                closeOverlay()  // Exam mode's break screen, if it's still up: the numbers take over
            }
        } else {
            rest?.close()
            rest = nil
        }
    }

    // Pulsing red layer over every screen (above full-screen apps and the menu bar) until a button is picked.
    // `exam`: Exam mode's screen instead (examBlockEnded).
    func showOverlay(exam screen: ExamScreen? = nil) {
        closeOverlay()
        IOPMAssertionDeclareUserActivity("Tomatime time's up" as CFString, kIOPMUserActiveLocal, &screenOn)
        let canExtend = focused + 1 <= maxFocusMinutes
        let examScreen = screen
        overlays = NSScreen.screens.map { screen in
            let w = OverlayWindow(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                                  backing: .buffered, defer: false)
            w.hidesOnDeactivate = false
            w.setFrame(screen.frame, display: false)
            w.level = .screenSaver
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            w.isOpaque = false
            w.backgroundColor = .clear
            w.isReleasedWhenClosed = false
            let content = w.contentView!

            let glow = NSView(frame: content.bounds)
            glow.autoresizingMask = [.width, .height]
            glow.wantsLayer = true
            glow.layer?.backgroundColor = NSColor.systemRed.cgColor
            glow.layer?.opacity = 0.45
            if gentle {
                glow.layer?.backgroundColor = nil
                waterfall(glow.layer!, size: screen.frame.size, scale: screen.backingScaleFactor)
            } else if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                // slow fade, well under the 3-flashes-per-second seizure threshold
                let pulse = CABasicAnimation(keyPath: "opacity")
                pulse.fromValue = 0.2
                pulse.toValue = 0.6
                pulse.duration = 0.8
                pulse.autoreverses = true
                pulse.repeatCount = .infinity
                glow.layer?.add(pulse, forKey: "pulse")
            }

            let title = NSTextField(labelWithString: examScreen?.title ?? "\(tier.name) tomato done!")
            title.font = .boldSystemFont(ofSize: 40)
            title.textColor = .white
            let sub = NSTextField(wrappingLabelWithString: examScreen?.sub ?? "You focused \(Int(focused)) min · \(todayText())")
            sub.font = .systemFont(ofSize: 20)
            sub.textColor = .white
            sub.alignment = .center
            sub.isSelectable = false
            // default button (Return): the group break after a group tomato, else 5 min break then next
            let inGroup = group.gid != nil
            let next = button("5 min break, then next session", #selector(break5ThenNext),
                              color: inGroup ? NSColor(white: 1, alpha: 0.2) : .controlAccentColor)
            if !inGroup { next.keyEquivalent = "\r" }
            var others = [button("5 min break", #selector(break5)), button("10 min break", #selector(break10))]
            if canExtend {
                others.append(button("1 more minute", #selector(oneMore)))
                if examScreen == nil { w.onDigit = { [weak self] in self?.moreMinutes($0) } }
            }
            let done = button("End session", #selector(resetTapped))  // no break: back to a fresh tomato, not started
            done.keyEquivalent = "\u{1b}"  // Esc
            others.append(done)
            let row1 = NSStackView(views: [next, button("10 min break, then next session", #selector(break10ThenNext))])
            let row2 = NSStackView(views: others)
            [row1, row2].forEach { $0.spacing = 16 }
            var rows = [row1, row2]
            if inGroup {  // the group break, with the same tomato next, or one of the four picked right here
                let b = group.gid.flatMap { self.store.sessions[$0] }.flatMap(breakAfter) ?? groupBreakMinutes
                let together = button("\(Int(b)) min break, then next group tomato", #selector(groupBreak), color: .controlAccentColor)
                together.keyEquivalent = "\r"
                together.tag = -1
                let label = NSTextField(labelWithString: "…or make the next one:")
                label.font = .systemFont(ofSize: 15)
                label.textColor = NSColor(white: 1, alpha: 0.8)
                let picks = tiers.enumerated().map { i, t in
                    let p = button("\(t.name) \(Int(t.minutes))", #selector(groupBreak))
                    p.tag = i
                    return p
                }
                let pick = NSStackView(views: [label] + picks)
                pick.spacing = 10
                rows.insert(pick, at: 0)
                rows.insert(NSStackView(views: [together]), at: 0)
            }
            if let examScreen {  // nothing to choose: OK, or out
                let ok = button(examScreen.ok, examScreen.okAction, color: .controlAccentColor)
                ok.keyEquivalent = "\r"
                var buttons = [ok]
                if let leave = examScreen.leave {
                    let out = button(leave, #selector(resetTapped))
                    out.keyEquivalent = "\u{1b}"  // Esc
                    buttons.append(out)
                }
                rows = [NSStackView(views: buttons)]
                rows[0].spacing = 16
            }
            if w.onDigit != nil {
                let hint = NSTextField(labelWithString: "Press 1–9 for that many more minutes")
                hint.font = .systemFont(ofSize: 13)
                hint.textColor = NSColor(white: 1, alpha: 0.7)
                rows.append(NSStackView(views: [hint]))
            }
            let row = NSStackView(views: rows)
            row.orientation = .vertical
            row.spacing = 12

            let card = NSStackView(views: [NSImageView(image: tomato(tier.color, size: 110)), title, sub, row])
            card.orientation = .vertical
            card.spacing = 18
            card.edgeInsets = NSEdgeInsets(top: 36, left: 56, bottom: 36, right: 56)
            card.wantsLayer = true
            card.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.88).cgColor
            card.layer?.cornerRadius = 28
            card.translatesAutoresizingMaskIntoConstraints = false

            content.addSubview(glow)
            content.addSubview(card)
            if gentle {
                card.layer?.backgroundColor = NSColor(red: 0.91, green: 0.42, blue: 0.62, alpha: 0.95).cgColor
                card.layer?.cornerRadius = 40
                func pinkAccent(_ v: NSView) {  // the blue Return button turns hot pink
                    if v.layer?.backgroundColor == NSColor.controlAccentColor.cgColor {
                        v.layer?.backgroundColor = NSColor(red: 0.85, green: 0.16, blue: 0.48, alpha: 1).cgColor
                    }
                    v.subviews.forEach(pinkAccent)
                }
                pinkAccent(card)
                title.font = NSFont(name: "ChalkboardSE-Bold", size: 34) ?? title.font
                let letters = bouncyLetters("time is up!", fontSize: min(110, screen.frame.height * 0.11),
                                            drop: screen.frame.height)
                content.addSubview(letters)
                NSLayoutConstraint.activate([
                    letters.centerXAnchor.constraint(equalTo: content.centerXAnchor),
                    letters.bottomAnchor.constraint(equalTo: card.topAnchor, constant: -24),
                ])
                if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion && !CommandLine.arguments.contains("--overlay-shots") {
                    card.alphaValue = 0  // the buttons arrive once the letters have landed
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
                        NSAnimationContext.runAnimationGroup { $0.duration = 0.6; card.animator().alphaValue = 1 }
                    }
                }
            }
            NSLayoutConstraint.activate([
                card.centerXAnchor.constraint(equalTo: content.centerXAnchor),
                card.centerYAnchor.constraint(equalTo: content.centerYAnchor),
                card.widthAnchor.constraint(equalTo: row.widthAnchor, constant: 112),  // side padding
                row.widthAnchor.constraint(greaterThanOrEqualToConstant: 520),  // room for Exam mode's two lines
                sub.widthAnchor.constraint(lessThanOrEqualTo: row.widthAnchor),
            ])
            if !CommandLine.arguments.contains("--overlay-shots") { w.orderFrontRegardless() }
            return w
        }
        if overlays.first?.isVisible == true { overlays.first?.makeKey() }  // first screen = the one with the menu bar
    }

    func closeOverlay() {
        overlays.forEach { $0.orderOut(nil) }
        overlays = []
    }

    // Self-drawn pill buttons: system buttons look disabled because this menu-bar app is never frontmost.
    func button(_ title: String, _ action: Selector, color: NSColor = NSColor(white: 1, alpha: 0.2)) -> NSButton {
        pillButton(title, target: self, action: action, color: color)
    }
}

// The Cutesy Version's end of a tomato: a pink waterfall pours from the top of the screen to the bottom and keeps
// splashing droplets and little stars, instead of the pulsing red.
func waterfall(_ layer: CALayer, size: CGSize, scale: CGFloat) {
    let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    let water = CAGradientLayer()
    water.colors = [NSColor(red: 1, green: 0.72, blue: 0.84, alpha: 0.8).cgColor,
                    NSColor(red: 1, green: 0.84, blue: 0.78, alpha: 0.65).cgColor]
    water.anchorPoint = CGPoint(x: 0.5, y: 1)  // grows downward from the top edge
    water.bounds = CGRect(origin: .zero, size: size)
    water.position = CGPoint(x: size.width / 2, y: size.height)
    layer.addSublayer(water)
    if !still {
        let pour = CABasicAnimation(keyPath: "bounds.size.height")
        pour.fromValue = 0
        pour.toValue = size.height
        pour.duration = 1.6
        pour.timingFunction = CAMediaTimingFunction(name: .easeIn)  // speeds up like falling water
        water.add(pour, forKey: "pour")
    }
    let dot = { (color: NSColor, d: CGFloat, star: Bool) -> CGImage? in
        let img = NSImage(size: CGSize(width: d, height: d), flipped: false) { r in
            color.setFill()
            if star {
                let p = NSBezierPath()
                for i in 0..<10 {
                    let a = CGFloat(i) * .pi / 5 + .pi / 2, rad = i % 2 == 0 ? d / 2 : d / 5
                    let pt = CGPoint(x: r.midX + cos(a) * rad, y: r.midY + sin(a) * rad)
                    i == 0 ? p.move(to: pt) : p.line(to: pt)
                }
                p.close(); p.fill()
            } else { NSBezierPath(ovalIn: r).fill() }
            return true
        }
        return img.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }
    let drops = CAEmitterLayer()
    drops.emitterShape = .line
    drops.emitterPosition = CGPoint(x: size.width / 2, y: size.height + 20)
    drops.emitterSize = CGSize(width: size.width, height: 1)
    drops.frame = CGRect(origin: .zero, size: size)
    let colors: [NSColor] = [.white, NSColor(red: 1, green: 0.6, blue: 0.78, alpha: 1), .systemPink, .systemYellow]
    drops.emitterCells = colors.enumerated().map { i, c in
        let cell = CAEmitterCell()
        cell.contents = dot(c, 24, i >= 2)
        cell.birthRate = still ? 0 : (i < 2 ? 40 : 6)
        cell.lifetime = Float(size.height / 300) + 1
        cell.velocity = 350
        cell.velocityRange = 150
        cell.emissionLongitude = -.pi / 2  // straight down
        cell.yAcceleration = -400
        cell.scale = 0.5
        cell.scaleRange = 0.3
        cell.spin = i >= 2 ? 2 : 0
        cell.spinRange = 3
        return cell
    }
    layer.addSublayer(drops)
}

// "time is up!" in round rainbow letters that each fall from the top of the screen and bounce into place.
func bouncyLetters(_ text: String, fontSize: CGFloat, drop: CGFloat) -> NSStackView {
    let font = NSFont(name: "ChalkboardSE-Bold", size: fontSize) ?? .boldSystemFont(ofSize: fontSize)
    let rainbow: [NSColor] = [.systemPink, .systemOrange, .systemYellow, .systemGreen, .systemTeal, .systemPurple]
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
    shadow.shadowOffset = NSSize(width: 0, height: -4)
    shadow.shadowBlurRadius = 6
    let row = NSStackView(views: text.enumerated().map { i, ch in
        let l = NSTextField(labelWithAttributedString: NSAttributedString(string: String(ch), attributes: [
            .font: font, .foregroundColor: rainbow[i % rainbow.count], .shadow: shadow,
            .strokeColor: NSColor.white, .strokeWidth: -3]))
        l.wantsLayer = true
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let fall = CASpringAnimation(keyPath: "transform.translation.y")
            fall.fromValue = drop
            fall.toValue = 0
            fall.damping = 9
            fall.initialVelocity = -5
            fall.duration = fall.settlingDuration
            fall.beginTime = CACurrentMediaTime() + 0.25 + Double(i) * 0.09
            fall.fillMode = .backwards  // waits up above until its turn
            l.layer?.add(fall, forKey: "fall")
        }
        return l
    })
    row.spacing = 2
    row.translatesAutoresizingMaskIntoConstraints = false
    row.setAccessibilityLabel(text)
    return row
}

// Self-drawn pill buttons for the red screen and the group countdown.
func pillButton(_ title: String, target: AnyObject, action: Selector, color: NSColor = NSColor(white: 1, alpha: 0.2)) -> NSButton {
    let b = NSButton(title: title, target: target, action: action)
    b.isBordered = false
    b.wantsLayer = true
    b.layer?.backgroundColor = color.cgColor
    b.layer?.cornerRadius = 12
    b.attributedTitle = NSAttributedString(string: title, attributes: [
        .foregroundColor: NSColor.white, .font: NSFont.systemFont(ofSize: 16, weight: .semibold)])
    NSLayoutConstraint.activate([
        b.heightAnchor.constraint(equalToConstant: 44),
        b.widthAnchor.constraint(equalToConstant: b.intrinsicContentSize.width + 40),
    ])
    return b
}

MainActor.assumeIsolated {  // top-level code runs on the main thread
    let app = NSApplication.shared
    let delegate = App()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)  // menu bar only, no Dock icon
    app.run()
}
