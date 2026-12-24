// The app's whole interface: one small window of a fixed size. Opening the app shows it, closing it
// leaves the hot keys working in the background, with nothing in the Dock or the menu bar.
// The window.swift of #HEX and OCR, grown from one shortcut row to one per action; Check for Updates… 32 pt
// under the version as in theirs. 420 pt wide, not 340 (2026-11-14, measured with the real fonts and AppKit's own
// sizeToFit): the longest label is ru «Снимок выбранной области» (179 pt), the widest key button ru «Нажмите
// сочетание» (152 pt as AppKit sizes it), the longest switch label uk «Відкривати під час входу в систему» (226 pt).
// 20 pt margins, 12 pt between a label and its control, key buttons 160 pt: 208 pt of label, 29 to spare.
// `extra` (0.2: where captures go, destinations.swift) sits between the key rows and Open at Login, in the same columns.
//
// - Hot keys are Carbon RegisterEventHotKey: no Accessibility permission. Stored as virtual key codes,
//   physical keys, so they work in every keyboard layout.
// - macOS does not report a key held by another app: RegisterEventHotKey answers noErr, and both apps
//   then act on one press (measured on 27.2.1 with two processes). The author's own single-function
//   apps (OCR, #HEX) are known: while one runs with the same key, that row stays off and names it.
//   Keys of other apps can't be seen. macOS acts on its own keys before an app hears them, so only
//   what reaches the app is checked.

import AppKit
import Carbon.HIToolbox
import ServiceManagement

struct Shortcut: Equatable {
    var key: Int    // virtual key code
    var mods: Int   // Carbon modifiers: cmdKey, optionKey, controlKey, shiftKey
}

/// A stored key that is none (a hand-edited or damaged value) gives the default: registering it would trap at launch.
func storedShortcut(_ d: UserDefaults, _ id: String, default normal: Shortcut) -> Shortcut {
    guard d.object(forKey: "\(id).key") != nil else { return normal }
    let s = Shortcut(key: d.integer(forKey: "\(id).key"), mods: d.integer(forKey: "\(id).mods"))
    guard (0...0x7F).contains(s.key), s.mods >= 0, s.mods & ~(cmdKey | optionKey | controlKey | shiftKey) == 0 else { return normal }
    return needs(s) == nil || s.mods == cmdKey ? s : normal   // a ⌘ key set before those were refused stays, with the note on its row
}

/// Why this cannot be a key for the whole Mac, nil when it can. A plain letter or Shift + letter would stop typing that
/// letter everywhere (F-keys type nothing); ⌘ alone with any other key is every app's own (⌘C, ⌘⌫, ⌘↩, ⌘←): ⌘W pressed
/// here to close the window took closing windows away from all of them. ⌘Esc is the default of Cancel Recording.
func needs(_ s: Shortcut) -> String? {
    if functionKeys[s.key] != nil { return nil }
    if s.mods & (cmdKey | optionKey | controlKey) == 0 { return L("Needs ⌘, ⌥ or ⌃") }
    if s.mods == cmdKey && s.key != kVK_Escape { return L("Needs ⌥, ⌃ or ⇧ too") }
    return nil
}

struct Row {
    let id: String          // the name its key is stored under
    let label: String
    let defaultShortcut: Shortcut
    let action: () -> Void
    let onlyWhileRecording: Bool   // registered only while a recording runs (Cancel Recording's ⌘Esc)
    let tip: String?               // the row's tooltip
    let quiet: (() -> Void)?       // what the key does with ⇧ added
    init(id: String = "", label: String, defaultShortcut: Shortcut, onlyWhileRecording: Bool = false, tip: String? = nil, quiet: (() -> Void)? = nil, action: @escaping () -> Void) {
        self.id = id.isEmpty ? label : id; self.label = label; self.defaultShortcut = defaultShortcut
        self.onlyWhileRecording = onlyWhileRecording; self.tip = tip; self.quiet = quiet; self.action = action
    }
}

/// The author's apps that each do one of this app's jobs, and the keys they use unless changed.
private let siblings: [(id: String, name: String, shortcut: Shortcut)] = [
    ("com.geragaraza.ocr", "OCR", Shortcut(key: kVK_ANSI_6, mods: cmdKey | optionKey)),
    ("com.geragaraza.hex", "#HEX", Shortcut(key: kVK_ANSI_0, mods: cmdKey | optionKey))]

/// The name of a running sibling app holding this key, if any.
private func heldBySibling(_ s: Shortcut) -> String? {
    for app in siblings where !NSRunningApplication.runningApplications(withBundleIdentifier: app.id).isEmpty {
        let key = CFPreferencesCopyAppValue("key" as CFString, app.id as CFString) as? Int
        let mods = CFPreferencesCopyAppValue("mods" as CFString, app.id as CFString) as? Int
        let theirs = key.map { Shortcut(key: $0, mods: mods ?? 0) } ?? app.shortcut
        if theirs == s { return app.name }
    }
    return nil
}

private let functionKeys: [Int: String] = [
    kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7",
    kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13", kVK_F14: "F14",
    kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20"]

private let namedKeys: [Int: String] = [
    kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_Home: "↖", kVK_End: "↘",
    kVK_PageUp: "⇞", kVK_PageDown: "⇟", kVK_ForwardDelete: "⌦", kVK_Delete: "⌫", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Space: "Space", kVK_Escape: "Esc"]

// The Latin character of a key, whatever layout is on: a shortcut reads ⌘K, not ⌘Л.
private func keyName(_ key: Int) -> String {
    if let name = functionKeys[key] ?? namedKeys[key] { return name }
    guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
          let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return "?" }
    let data = unsafeBitCast(raw, to: CFData.self)
    let layout = unsafeBitCast(CFDataGetBytePtr(data), to: UnsafePointer<UCKeyboardLayout>.self)
    var dead: UInt32 = 0, count = 0
    var chars = [UniChar](repeating: 0, count: 4)
    UCKeyTranslate(layout, UInt16(key), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                   OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 4, &count, &chars)
    return String(utf16CodeUnits: chars, count: count).uppercased()
}

func title(_ s: Shortcut) -> String {
    (s.mods & controlKey != 0 ? "⌃" : "") + (s.mods & optionKey != 0 ? "⌥" : "")
        + (s.mods & shiftKey != 0 ? "⇧" : "") + (s.mods & cmdKey != 0 ? "⌘" : "") + keyName(s.key)
}

// Keys macOS lists as its own. Most never reach the app; the ones that do are named as a conflict.
private func takenByMacOS(_ s: Shortcut) -> Bool {
    var list: Unmanaged<CFArray>?
    guard CopySymbolicHotKeys(&list) == noErr, let all = list?.takeRetainedValue() as? [[String: Any]] else { return false }
    let mask = cmdKey | optionKey | controlKey | shiftKey
    return all.contains {
        ($0[kHISymbolicHotKeyEnabled] as? Bool) == true && ($0[kHISymbolicHotKeyCode] as? Int) == s.key
            && (($0[kHISymbolicHotKeyModifiers] as? Int) ?? -1) & mask == s.mods
    }
}

// Open at Login is a launchd agent (Contents/Library/LaunchAgents in the bundle) that passes --login:
// an app started as a login item can't otherwise tell that from being opened by hand, and only the
// second should show the window. The agent's copy only starts the app through `open` and exits,
// because launchd kills what it started when the agent is unregistered, and that would take the
// running app down with the switch.
func startInBackgroundIfAtLogin() {
    guard Array(CommandLine.arguments.dropFirst()) == ["--login"] else { return }   // exactly what the LaunchAgent passes: `pixlift-cli ocr --login` must not start the app instead
    let me = ProcessInfo.processInfo.processIdentifier
    // At login macOS may still be too busy to open anything: asked again, since nobody would see that the app is missing.
    for i in 0..<5 {
        if i > 0 { sleep(2) }
        // Opened meanwhile by somebody else: another `open` would only bring up its window.
        if NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "").contains(where: { $0.processIdentifier != me }) { exit(0) }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        p.arguments = ["-g", Bundle.main.bundlePath, "--args", "--background"]
        if (try? p.run()) != nil { p.waitUntilExit(); if p.terminationStatus == 0 { exit(0) } }
    }
    exit(1)
}

// The interface is in English only (2026-11-15; ru and uk from 2026-11-08 to then): L() returns its English key.
// Wording of macOS's own terms (Open at Login, Quit, Privacy & Security) is copied from its .loctable files.
func L(_ s: String) -> String { NSLocalizedString(s, comment: "") }

/// Whether macOS takes this key as a hot key: registered for a moment and let go (a row whose key is off until a
/// recording runs is checked this way when its key is recorded).
func registrable(_ s: Shortcut) -> Bool {
    var ref: EventHotKeyRef?
    let id = EventHotKeyID(signature: OSType(0x4B45_5954), id: 99)   // 'KEYT'
    guard RegisterEventHotKey(UInt32(s.key), UInt32(s.mods), id, GetEventDispatcherTarget(), 0, &ref) == noErr else { return false }
    if let ref { UnregisterEventHotKey(ref) }
    return true
}

// Carbon's handler is a C function and can capture nothing.
private var onHotKey: ((UInt32) -> Void)?

/// Above 0 while an alert is open: nothing new starts then (App.alertOpen). Without it a key pressed under an error alert
/// ran its action inside the alert's modal loop, and a failing action stacked a second alert on the first (stress matrix
/// 2026-11-27: recording toggled 5 times a second, up to 52 s beachballs). A running recording can still be stopped.
var reportsOpen = 0
/// Of these, alerts run inside a block of the main queue or a main-actor task (App.alert, whose answer the task waits for).
/// Their nested run loop does not drain the main queue (measured 2026-12-22), so what arrives meanwhile would run after.
var blockingAlerts = 0

private var reports: [(title: String, details: String, copy: Bool)] = []
private var showingReports = false

/// Tells the person, one alert after another, without holding up the caller: from the run loop itself, not from the
/// caller's task, or every other task (a recording that starts or ends, a command over the socket) waited for the click.
/// `copy` false: no Copy button, because the clipboard holds the only copy of a capture.
func report(_ title: String, _ details: String, copy: Bool = true) {
    reports.append((title, details, copy))
    guard !showingReports else { return }
    showingReports = true
    reportsOpen += 1   // from now: the next key must not start what fails again
    RunLoop.main.perform(inModes: [.common]) {
        while !reports.isEmpty { let r = reports.removeFirst(); showReport(r.title, r.details, copy: r.copy) }
        showingReports = false
        reportsOpen -= 1
    }
}

private func showReport(_ title: String, _ details: String, copy: Bool) {
    NSApp.activate(ignoringOtherApps: true)
    let a = NSAlert()
    a.messageText = title
    let field = NSTextView(frame: NSRect(x: 0, y: 0, width: 420, height: 120))
    field.string = details; field.isEditable = false; field.isSelectable = true
    field.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
    let scroll = NSScrollView(frame: field.frame); scroll.documentView = field; scroll.hasVerticalScroller = true
    a.accessoryView = scroll
    a.addButton(withTitle: "OK")
    if copy { a.addButton(withTitle: L("Copy")) }
    a.window.level = .floating   // as the app's other alerts: behind another window it would leave every key dead unseen
    if a.runModal() == .alertSecondButtonReturn {
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString("\(title)\n\(details)", forType: .string)
    }
}

// The app's own icon, as Finder shows it now: on macOS 26+ the icon follows the theme (Assets.car), so it is fetched
// again whenever the window's appearance changes; NSApp.applicationIconImage keeps the one from launch.
final class AppIconView: NSImageView {
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); refresh() }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); refresh() }
    // NSWorkspace hands the icon over at 32 x 32 pt and NSImageView only scales down, so it would show at half the
    // view's size: the image is given the view's size (the icon is multi-resolution, so it stays sharp).
    private func refresh() {
        let icon = NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)
        icon.size = bounds.size
        image = icon
    }
}

@MainActor final class AppWindow: NSObject, NSWindowDelegate {
    let name: String
    let rows: [Row]
    var shortcuts: [Shortcut]
    var hotKeys: [EventHotKeyRef?]
    private var quietKeys: [Int: EventHotKeyRef] = [:]   // the rows' keys with ⇧ added (Row.quiet), by row; their ids from quietID
    private static let quietID = 100
    var holder: [String?]          // a sibling app holding the row's key
    var failed: [Bool]             // the row's key was refused
    var recordingRow: Int?         // the row whose key is being recorded
    /// A screen recording runs: the rows that exist only then (Row.onlyWhileRecording) are registered, and let go after.
    var recording = false {
        didSet { if recording != oldValue { for i in rows.indices where rows[i].onlyWhileRecording && i != recordingRow { register(i) } } }
    }
    let panel: NSPanel
    var buttons: [NSButton] = []
    var labels: [NSTextField] = []
    var notes: [NSTextField] = []  // a row's state, under its label
    let loginSwitch = NSSwitch()
    /// The key monitor's token, kept so the monitor is owned (an unkept token shows in `leaks` as a root leak).
    private var keyMonitor: Any?

    static let W: CGFloat = 420, M: CGFloat = 20, controlW: CGFloat = 160, rowH: CGFloat = 34
    let rowsY: CGFloat             // the lowest key row
    let extra: NSView?

    init(name: String, rows: [Row], extra: NSView? = nil, showAtLaunch: Bool = true) {
        self.name = name
        self.rows = rows
        self.extra = extra
        rowsY = 96 + (extra.map { $0.frame.height } ?? 0)
        let d = UserDefaults.standard
        shortcuts = rows.map { r in
            storedShortcut(d, r.id, default: r.defaultShortcut)
        }
        hotKeys = Array(repeating: nil, count: rows.count)
        holder = Array(repeating: nil, count: rows.count)
        failed = Array(repeating: false, count: rows.count)
        let top = rowsY + CGFloat(rows.count - 1) * Self.rowH + 28
        // Non-activating: it takes the keys even when macOS declines to bring a background app forward.
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: Self.W, height: top + 172), styleMask: [.titled, .closable, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()

        onHotKey = { [weak self] n in
            guard let self, n >= 1, self.recordingRow == nil else { return }
            if Int(n) > Self.quietID { self.rows[Int(n) - Self.quietID - 1].quiet?(); return }
            guard Int(n) <= self.rows.count else { return }
            let i = Int(n) - 1
            // Cancel Recording: the press is another app's when that app's recording started later (order.swift).
            if self.rows[i].onlyWhileRecording && !RecordingOrder.shared.isLatest(key: self.shortcuts[i].key, mods: self.shortcuts[i].mods) { return }
            self.rows[i].action()
        }
        var specs = [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))]
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            // Under such an alert the press is dropped here, where it arrives: the block would run once the alert is closed,
            // when nobody expects it any more.
            if blockingAlerts == 0 { DispatchQueue.main.async { onHotKey?(id.id) } }
            return noErr
        }, 1, &specs, nil, nil)

        build()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self else { return e }
            return self.keyDown(e)
        }
        // A sibling that quits frees its key, one that starts takes it.
        for n in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: n, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard siblings.contains(where: { $0.id == app?.bundleIdentifier }) else { return }
                MainActor.assumeIsolated { self?.registerAll(); self?.refresh() }
            }
        }

        registerAll()
        // Open at Login stays off until a person turns it on: an app adds nothing to their login items by itself.
        // The switch is in this window, which the first launch shows.
        let first = !d.bool(forKey: "launched")
        if first { d.set(true, forKey: "launched") }
        if showAtLaunch && (first || failed.contains(true) || !CommandLine.arguments.contains("--background")) { show() }
    }

    /// A row's state in words, for the window and for tests.
    func describe(_ i: Int) -> String {
        if let h = holder[i] { return String(format: L("Used by %@"), h) }
        if failed[i] { return L("This shortcut can’t be used") }
        return hotKeys[i] == nil && !rows[i].onlyWhileRecording ? L("None") : title(shortcuts[i])
    }

    // MARK: window

    func build() {
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.delegate = self
        panel.titlebarAppearsTransparent = true
        panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true
        let v = panel.contentView!
        let W = Self.W, M = Self.M
        let top = rowsY + CGFloat(rows.count - 1) * Self.rowH + 28

        func text(_ s: String, _ font: NSFont, _ color: NSColor, _ frame: NSRect, _ align: NSTextAlignment) -> NSTextField {
            let l = NSTextField(labelWithString: s)
            l.font = font; l.textColor = color; l.alignment = align; l.frame = frame
            l.lineBreakMode = .byTruncatingTail
            v.addSubview(l)
            return l
        }

        let icon = AppIconView(frame: NSRect(x: (W - 64) / 2, y: top + 82, width: 64, height: 64))
        v.addSubview(icon)
        _ = text(name, .boldSystemFont(ofSize: 15), .labelColor, NSRect(x: M, y: top + 56, width: W - 2 * M, height: 20), .center)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        _ = text(version, .systemFont(ofSize: 11), .secondaryLabelColor, NSRect(x: M, y: top + 40, width: W - 2 * M, height: 14), .center)
        // Updates.shared is made on the first click, not here: the off-screen tests build this window without Sparkle running.
        let updates = NSButton(title: L("Check for Updates…"), target: self, action: #selector(checkForUpdates))
        updates.bezelStyle = .rounded
        updates.controlSize = .small
        updates.font = .systemFont(ofSize: 11)
        updates.refusesFirstResponder = true
        updates.sizeToFit()
        updates.frame.origin = NSPoint(x: (W - updates.frame.width) / 2, y: top + 8)
        v.addSubview(updates)

        let buttonW = Self.controlW, labelW = W - 2 * M - buttonW - 12
        for (i, row) in rows.enumerated() {
            let y = rowsY + CGFloat(rows.count - 1 - i) * Self.rowH
            labels.append(text(row.label, .systemFont(ofSize: 13), .labelColor, NSRect(x: M, y: y + 5, width: labelW, height: 18), .left))
            notes.append(text("", .systemFont(ofSize: 10), .secondaryLabelColor, NSRect(x: M, y: y - 1, width: labelW, height: 13), .left))
            let b = NSButton(title: "", target: self, action: #selector(keyButtonClicked(_:)))
            b.frame = NSRect(x: W - M - buttonW, y: y, width: buttonW, height: 28)
            b.bezelStyle = .rounded
            b.setButtonType(.pushOnPushOff)
            b.tag = i
            b.refusesFirstResponder = true
            b.toolTip = row.tip
            labels[i].toolTip = row.tip
            v.addSubview(b)
            buttons.append(b)
        }

        if let extra {
            extra.frame.origin = NSPoint(x: 0, y: 90)
            v.addSubview(extra)
        }

        loginSwitch.controlSize = .small
        loginSwitch.sizeToFit()
        _ = text(L("Open at Login"), .systemFont(ofSize: 13), .labelColor, NSRect(x: M, y: 59, width: W - 2 * M - loginSwitch.frame.width - 12, height: 18), .left)
        loginSwitch.frame.origin = NSPoint(x: W - M - loginSwitch.frame.width + 5, y: 58)   // the switch draws 5 pt inside its frame
        loginSwitch.target = self; loginSwitch.action = #selector(loginChanged)
        loginSwitch.refusesFirstResponder = true
        loginSwitch.setAccessibilityLabel(L("Open at Login"))
        loginSwitch.isEnabled = false   // until macOS has said how it stands (refreshLogin)
        v.addSubview(loginSwitch)

        // The repository's address comes from Info.plist (GitHubURL, written by ./build from the app's name).
        let github = Bundle.main.object(forInfoDictionaryKey: "GitHubURL") as? String ?? "https://github.com/geragarazagh"
        var x = M
        for (label, url) in [(L("Herman Harazha"), "https://geragaraza.com"), (L("GitHub"), github)] {
            let b = NSButton(title: label, target: self, action: #selector(openLink(_:)))
            b.isBordered = false
            b.attributedTitle = NSAttributedString(string: label, attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.linkColor])
            b.toolTip = url
            b.refusesFirstResponder = true
            b.sizeToFit()
            b.frame.origin = NSPoint(x: x, y: 20)
            v.addSubview(b)
            x += b.frame.width + 12
        }
        // A background app with no menu has no other way to be stopped.
        let quit = NSButton(title: L("Quit"), target: NSApp, action: #selector(NSApplication.terminate(_:)))
        quit.bezelStyle = .rounded
        quit.controlSize = .small
        quit.font = .systemFont(ofSize: 11)
        quit.refusesFirstResponder = true
        quit.sizeToFit()
        quit.frame.origin = NSPoint(x: W - M - quit.frame.width, y: 16)
        v.addSubview(quit)
    }

    /// Tab reaches the controls when the person has turned Keyboard navigation on in macOS; without it nothing here takes
    /// the focus, and no ring stands on the first button.
    private func followKeyboardNavigation() {
        func each(_ v: NSView) {
            for c in v.subviews { (c as? NSControl).map { if !($0 is NSTextField) { $0.refusesFirstResponder = !NSApp.isFullKeyboardAccessEnabled } }; each(c) }
        }
        panel.contentView.map(each)
        panel.recalculateKeyViewLoop()
    }

    func show() {
        refresh()
        followKeyboardNavigation()
        if !panel.isVisible { panel.center() }
        panel.orderFrontRegardless()
        panel.makeKey()
        NSApp.activate(ignoringOtherApps: true)
        Updates.shared.appOpened()
    }

    @objc func checkForUpdates() { Updates.shared.check() }

    func refresh() {
        (extra as? DestinationsView)?.refresh()
        for i in rows.indices { setNote(i, holder[i].map { String(format: L("Used by %@"), $0) } ?? (failed[i] ? L("This shortcut can’t be used") : needs(shortcuts[i]) ?? (!rows[i].onlyWhileRecording && takenByMacOS(shortcuts[i]) ? L("Conflicts with macOS") : ""))) }
        for (i, b) in buttons.enumerated() {
            b.state = .off
            b.title = recordingRow == i ? L("Press a shortcut") : (hotKeys[i] == nil && holder[i] == nil && !rows[i].onlyWhileRecording ? L("None") : title(shortcuts[i]))
            b.state = recordingRow == i ? .on : .off
            b.setAccessibilityLabel("\(rows[i].label), \(b.title)")   // the key alone does not say what it does
            let tip = rows[i].quiet == nil || quietKeys[i] != nil ? rows[i].tip : nil   // ⇧ is offered only where it works
            b.toolTip = tip; labels[i].toolTip = tip
            b.setAccessibilityHelp(tip)
            // A key another app holds is shown, greyed: it works again when that app quits.
            if holder[i] != nil && recordingRow != i {
                b.attributedTitle = NSAttributedString(string: b.title, attributes: [.foregroundColor: NSColor.disabledControlTextColor, .font: b.font as Any])
            }
        }
        refreshLogin()
    }

    /// `status` is a synchronous call to smd: on the main thread it held the window up to 7.7 s in a test machine each time
    /// it showed or became key (stress matrix 2026-11-27). Asked off the main thread; an answer older than the person's
    /// click is dropped. As in #HEX and OCR.
    func refreshLogin() {
        if loginChanging { return }
        loginAsked += 1
        let mine = loginAsked
        let plist = "\(Bundle.main.bundleIdentifier ?? "").login.plist"
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let on = SMAppService.agent(plistName: plist).status == .enabled
            DispatchQueue.main.async { if let self, mine == self.loginAsked, !self.loginChanging { self.loginSwitch.state = on ? .on : .off; self.loginSwitch.isEnabled = true } }
        }
    }
    private var loginAsked = 0

    /// A note under a row's label; the label moves up to make room for it.
    func setNote(_ i: Int, _ s: String) {
        guard i < notes.count else { return }
        notes[i].stringValue = s
        let y = rowsY + CGFloat(rows.count - 1 - i) * Self.rowH
        labels[i].frame.origin.y = s.isEmpty ? y + 5 : y + 11
    }

    func windowDidBecomeKey(_ n: Notification) { refreshLogin() }
    func windowDidResignKey(_ n: Notification) { cancelRecording() }
    func windowWillClose(_ n: Notification) { cancelRecording() }

    @objc func openLink(_ b: NSButton) {
        if let s = b.toolTip, let u = URL(string: s) { NSWorkspace.shared.open(u) }
    }

    @objc func loginChanged() {
        // Off the main thread, as refreshLogin asks: each of these calls waits for smd, seconds on a busy Mac.
        loginChanging = true
        loginAsked += 1   // a question asked before the click may be answered after it is carried out
        loginSwitch.isEnabled = false
        let on = loginSwitch.state == .on, plist = "\(Bundle.main.bundleIdentifier ?? "").login.plist"
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let login = SMAppService.agent(plistName: plist)
            var failed: String?
            do {
                if on {
                    if login.status != .requiresApproval { try login.register() }
                } else {
                    try login.unregister()
                }
            } catch { failed = "\(error)" }
            let now = login.status, problem = failed
            DispatchQueue.main.async {
                guard let self else { return }
                self.loginChanging = false
                self.loginSwitch.state = now == .enabled ? .on : .off
                self.loginSwitch.isEnabled = true
                if let problem { report("\(self.name): \(L("Open at Login"))", problem) }
                // Switched off by the person in System Settings before: only there it goes on again.
                if on && now == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            }
        }
    }
    private var loginChanging = false   // a click is being carried out: it says how the switch stands when it is done

    // MARK: hot keys

    /// The keys with ⇧: only beside a key that works, and never one that another row has.
    private func registerQuiet() {
        for k in quietKeys.values { UnregisterEventHotKey(k) }
        quietKeys = [:]
        guard recordingRow == nil else { return }   // a key being recorded may be one of these: registered, it would not arrive
        for i in rows.indices where rows[i].quiet != nil && hotKeys[i] != nil && shortcuts[i].mods & shiftKey == 0 {
            let s = Shortcut(key: shortcuts[i].key, mods: shortcuts[i].mods | shiftKey)
            guard !shortcuts.contains(s), heldBySibling(s) == nil, !takenByMacOS(s) else { continue }
            var ref: EventHotKeyRef?
            RegisterEventHotKey(UInt32(s.key), UInt32(s.mods), EventHotKeyID(signature: OSType(0x4B45_5931), id: UInt32(Self.quietID + i + 1)), GetApplicationEventTarget(), 0, &ref)
            if let ref { quietKeys[i] = ref }
        }
    }

    func register(_ i: Int) {
        defer { registerQuiet() }
        unregister(i)
        guard recording || !rows[i].onlyWhileRecording else { holder[i] = nil; failed[i] = false; announceCancel(i); return }
        holder[i] = heldBySibling(shortcuts[i])
        guard holder[i] == nil else { failed[i] = false; announceCancel(i); return }
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: OSType(0x4B45_5931), id: UInt32(i + 1))
        failed[i] = RegisterEventHotKey(UInt32(shortcuts[i].key), UInt32(shortcuts[i].mods), id, GetApplicationEventTarget(), 0, &ref) != noErr
        hotKeys[i] = failed[i] ? nil : ref
        announceCancel(i)
    }

    /// Tells the other recording apps (order.swift) which cancel key this recording listens to, or that none: the key
    /// is off, held by a sibling, refused, or the recording has ended.
    private func announceCancel(_ i: Int) {
        guard rows[i].onlyWhileRecording else { return }
        RecordingOrder.shared.set(cancelKey: hotKeys[i] == nil ? nil : (shortcuts[i].key, shortcuts[i].mods))
    }

    func unregister(_ i: Int) {
        if let k = hotKeys[i] { UnregisterEventHotKey(k) }
        hotKeys[i] = nil
    }

    func registerAll() { for i in rows.indices where i != recordingRow { register(i) } }

    // MARK: recording a key

    @objc func keyButtonClicked(_ b: NSButton) {
        let same = recordingRow == b.tag
        cancelRecording()
        if !same { startRecording(b.tag) }
    }

    // The row's key is unregistered first: a registered hot key never reaches the app as a key
    // press, so pressing the same key again could not be recorded.
    func startRecording(_ i: Int) {
        recordingRow = i
        unregister(i)
        registerQuiet()
        refresh()
    }

    func cancelRecording() {
        guard let i = recordingRow else { return }
        recordingRow = nil
        register(i)
        refresh()
    }

    func keyDown(_ e: NSEvent) -> NSEvent? {
        guard e.window === panel else { return e }
        let f = e.modifierFlags
        var mods = 0
        if f.contains(.command) { mods |= cmdKey }
        if f.contains(.option) { mods |= optionKey }
        if f.contains(.control) { mods |= controlKey }
        if f.contains(.shift) { mods |= shiftKey }
        let key = Int(e.keyCode)

        guard let i = recordingRow else {
            if key == kVK_Escape && mods == 0 || key == kVK_ANSI_W && mods == cmdKey { panel.performClose(nil); return nil }
            if key == kVK_ANSI_Q && mods == cmdKey { NSApp.terminate(nil); return nil }
            return e
        }
        if key == kVK_Escape && mods == 0 { cancelRecording(); return nil }
        if key == kVK_ANSI_W && mods == cmdKey { panel.performClose(nil); return nil }
        if key == kVK_ANSI_Q && mods == cmdKey { NSApp.terminate(nil); return nil }
        record(i, Shortcut(key: key, mods: mods))
        return nil
    }

    /// Shown and said: with VoiceOver a refused key looked as if it had been taken.
    private func refuse(_ i: Int, _ why: String) {
        setNote(i, why)
        NSAccessibility.post(element: panel, notification: .announcementRequested,
                             userInfo: [.announcement: "\(rows[i].label): \(why)", .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    func record(_ i: Int, _ new: Shortcut) {
        if let why = needs(new) { refuse(i, why); return }
        if shortcuts.indices.contains(where: { $0 != i && shortcuts[$0] == new }) { refuse(i, L("Already in use")); return }
        if takenByMacOS(new) { refuse(i, L("Conflicts with macOS")); return }
        let old = shortcuts[i]
        shortcuts[i] = new
        register(i)
        // A row off until a recording runs is tried for a moment, as macOS would take it then.
        if !recording && rows[i].onlyWhileRecording { failed[i] = !registrable(new) }
        if failed[i] { shortcuts[i] = old; failed[i] = false; refuse(i, L("This shortcut can’t be used")); return }
        UserDefaults.standard.set(new.key, forKey: "\(rows[i].id).key")   // nosemgrep (a shortcut key code in the app's own defaults, not a secret)
        UserDefaults.standard.set(new.mods, forKey: "\(rows[i].id).mods")
        recordingRow = nil
        registerQuiet()
        refresh()
    }
}
