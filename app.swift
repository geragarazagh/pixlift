// What each key does, the permissions, and where every capture goes (the settings: destinations.swift).
// The app's name lives in one place: the build script (Info.plist); the code reads it from the bundle.

import AppKit
import AVFoundation
import Carbon.HIToolbox

let appName = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Pixlift"

enum Action: CaseIterable {
    case area, window, screen, record, recordPortion, cancelRecording, text, colour

    var label: String {
        switch self {
        case .area: return L("Capture Selected Portion")   // macOS's own words (screencaptureui), ru and uk too
        case .window: return L("Capture Selected Window")
        case .screen: return L("Capture Entire Screen")
        case .record: return L("Record Entire Screen")
        case .recordPortion: return L("Record Selected Portion")
        case .text: return L("Copy Text")
        case .colour: return L("Copy Color")
        case .cancelRecording: return L("Cancel Recording")
        }
    }

    /// ⌥⌘ with the digits his mouse already sends: 7 8 9 screenshots, 0 records, 6 text (OCR's key), 5 colour. 4, the
    /// next free one in the row, records a portion.
    /// Cancel is ⌘Esc, STT's cancel key too: it is registered only while a recording runs (AppWindow.recording), and
    /// with both recording the press goes to the one started last (order.swift), the next press to the other.
    var defaultShortcut: Shortcut {
        if self == .cancelRecording { return Shortcut(key: kVK_Escape, mods: cmdKey) }
        let keys: [Action: Int] = [.area: kVK_ANSI_7, .window: kVK_ANSI_8, .screen: kVK_ANSI_9, .record: kVK_ANSI_0, .recordPortion: kVK_ANSI_4, .text: kVK_ANSI_6, .colour: kVK_ANSI_5]
        return Shortcut(key: keys[self]!, mods: cmdKey | optionKey)
    }

    var id: String {
        switch self {
        case .cancelRecording: return "cancel-recording"
        case .recordPortion: return "record-portion"
        default: return "\(self)"
        }
    }

    /// The same key with ⇧ records without the microphone. No setting for it (the author's decision, 2026-12-23).
    var hasQuiet: Bool { self == .record || self == .recordPortion }

    /// Keys that exist only while a recording runs: a held ⌘Esc would otherwise be taken from every other app.
    var onlyWhileRecording: Bool { self == .cancelRecording }

    /// What the window says about a key when the pointer rests on its row (crosshair.swift).
    var tip: String? {
        switch self {
        case .area: return L("Press twice to capture the same portion again")
        case .text: return L("Press twice to copy the text of the same portion again")
        case .record, .recordPortion: return L("Press with ⇧ to record without the microphone")
        default: return nil
        }
    }
}

@MainActor final class App: NSObject, NSApplicationDelegate {
    let clipboard: Clipboard
    let destinations = Destinations()
    let clipboardFiles: ClipboardFiles
    var sweeper: Timer?
    let engine = Engine()
    let sampler = NSColorSampler()
    var samplerSession = 0
    private var textSession = 0   // the last Copy Text asked for
    var interactive = false        // a crosshair or window picker of screencapture is up
    private var readingText = 0 {  // Copy Text at work: its text is not on the clipboard yet
        didSet { if quitWaits { quitWhenDelivered() } }
    }
    let crosshair = Crosshair()
    private var selecting: Action? // whose crosshair it is: only the same key pressed again takes the last portion
    private enum RecordingState {
        case idle
        case starting(generation: UInt64, task: Task<Void, Never>)
        case recording(recorder: Recorder, started: Date, generation: UInt64)
        case stopping(task: Task<Void, Never>)
    }

    private enum MicProbe: Sendable {
        case noDevice
        case authorized(String)
        case notDetermined(String)
        case denied
    }

    private var recordingState: RecordingState = .idle {
        didSet {
            publishRecordingState(); keepAwake()
            if case .stopping = recordingState { controlServer?.setSaving(true) } else { controlServer?.setSaving(false) }
        }
    }
    private var awake: NSObjectProtocol?
    private var lastBroadcastRecording = false
    private var controlServer: ControlServer?
    private let enableControlServer: Bool
    private var recordingGeneration: UInt64 = 0
    private var systemStoppedGeneration: UInt64 = 0
    private var systemStopReason: String?   // why, when macOS ended it while it was still starting
    private var cancelledGeneration: UInt64 = 0
    // `start` and `stop` over the control socket say what is wanted, not «the other state»: one that comes while a
    // recording is starting or being saved is kept until then. The keys are toggles and stay deaf in between.
    private var stoppedGeneration: UInt64 = 0
    private var startWhenIdle = false
    private var terminating = false
    var window: AppWindow?

    private var isRecording: Bool {
        if case .recording = recordingState { return true }
        return false
    }

    private var isRecordingActive: Bool {
        switch recordingState {
        case .starting, .recording: return true
        case .idle, .stopping: return false
        }
    }

    init(pasteboard: NSPasteboard, enableControlServer: Bool = true) {
        clipboard = Clipboard(pasteboard)
        clipboardFiles = ClipboardFiles(pasteboard: pasteboard)
        self.enableControlServer = enableControlServer
    }

    private func publishRecordingState(force: Bool = false) {
        let active = isRecordingActive
        guard force || active != lastBroadcastRecording else { return }
        lastBroadcastRecording = active
        window?.recording = active
        controlServer?.setRecording(active)
        if enableControlServer {
            RecordingIPC.broadcast(recording: active)
        }
    }

    /// While a recording runs, and until its file is delivered, the Mac and its display do not go to sleep for want of
    /// input: a long recording of something watched, not touched, would otherwise end or go black. Closing the lid,
    /// Sleep in the Apple menu and a flat battery still do what they do.
    private func keepAwake() {
        if case .idle = recordingState {
            if let awake { ProcessInfo.processInfo.endActivity(awake) }
            awake = nil
        } else if awake == nil {
            awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Recording the screen")
        }
    }

    private func handleControlCommand(_ cmd: String) {
        switch cmd {
        case "toggle":
            toggleRecording()
        case "start":
            switch recordingState {
            case .idle: if !terminating, screenAllowed() { beginRecording() }
            case .stopping: startWhenIdle = true
            case .starting(let generation, _):
                if stoppedGeneration == generation { stoppedGeneration = 0 }
                if cancelledGeneration == generation { startWhenIdle = true }
            case .recording: break
            }
        case "stop":
            startWhenIdle = false
            switch recordingState {
            case .recording(let r, let started, _): if !terminating { beginStopping(r, started: started) }
            case .starting(let generation, _): stoppedGeneration = generation
            case .idle, .stopping: break
            }
        default:
            break
        }
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        _ = Updates.shared   // starts the daily check (updates.swift)
        RecordingOrder.shared.listen()   // which recording ⌘Esc cancels when STT records too
        destinations.migrate(macOS: Destinations.macOSPrefs())   // before the window marks the app as launched
        clipboardFiles.sweep()
        recoverRecordings()
        sweeper = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.clipboardFiles.sweep() }
        }
        window = AppWindow(name: appName, rows: Action.allCases.map { a in
            Row(id: a.id, label: a.label, defaultShortcut: a.defaultShortcut, onlyWhileRecording: a.onlyWhileRecording, tip: a.tip,
                quiet: a.hasQuiet ? { [weak self] in self?.run(a, quiet: true) } : nil) { [weak self] in self?.run(a) }
        }, extra: DestinationsView(width: AppWindow.W, margin: AppWindow.M, controlW: AppWindow.controlW, settings: destinations))
        if enableControlServer {
            let server = ControlServer { [weak self] cmd in
                Task { @MainActor in self?.handleControlCommand(cmd) }
            }
            controlServer = server
            server.start()
            publishRecordingState(force: true)
        }
        // Vision compiles its model per app on first use (~30 s): done at launch, as OCR.app does, so the
        // first ⌥⌘6 is quick. It reads only its own test card, no screen.
        Task {
            await engine.warmUp()
            if let f = await engine.failure { report("\(appName): \(L("OCR self-test"))", f) }
        }
    }

    func applicationShouldHandleReopen(_ a: NSApplication, hasVisibleWindows: Bool) -> Bool {
        window?.show()
        return false
    }

    /// Screenshots being taken, or on their way to their folder and the clipboard. A quit waits for those taken (a crosshair
    /// still up is let go: it would wait for a click).
    private var delivering = 0 {
        didSet {
            if quitWaits { quitWhenDelivered() }
        }
    }
    private var quitWaits = false
    /// A quit answers once no screenshot and no text is on its way any more; nothing new is recorded meanwhile.
    private func quitWhenDelivered() {
        terminating = true
        quitWaits = delivering > 0 || readingText > 0
        if !quitWaits { return NSApp.reply(toApplicationShouldTerminate: true) }
        // For a text no longer than this: a reading that does not end held up a logout.
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
            guard let self, self.quitWaits, self.delivering == 0 else { return }
            self.quitWaits = false
            NSApp.reply(toApplicationShouldTerminate: true)
        }
    }
    private var shots = 0, lastShot = (count: -1, shot: 0)   // the last screenshot that went to the clipboard

    // Quit while recording: the file is finished and delivered first.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        switch recordingState {
        case .idle:
            guard delivering > 0 || readingText > 0 else { return .terminateNow }
            quitWhenDelivered()
            return .terminateLater
        case .recording(let r, let started, _):
            terminating = true
            let task = beginStopping(r, started: started)
            Task { await task.value; quitWhenDelivered() }
            return .terminateLater
        case .stopping(let task):
            terminating = true
            Task { await task.value; quitWhenDelivered() }
            return .terminateLater
        case .starting(_, let startTask):
            terminating = true
            Task {
                await startTask.value
                if case .stopping(let stopTask) = self.recordingState {
                    await stopTask.value
                }
                quitWhenDelivered()
            }
            return .terminateLater
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if enableControlServer {
            RecordingIPC.broadcast(recording: false)
        }
        controlServer?.stop()
        controlServer = nil
    }

    func run(_ a: Action, quiet: Bool = false) {
        switch a {
        case .area: still(.area)
        case .window: still(.window)
        case .screen: still(.screen)
        case .record: toggleRecording(quiet: quiet)
        case .recordPortion: recordPortion(quiet: quiet)
        case .cancelRecording: cancelRecording()
        case .text: text()
        case .colour: colour()
        }
    }

    // MARK: permissions

    /// Screen Recording, asked the first time a key needs it: macOS's own question once, then, for whoever
    /// declined or missed it, this app's alert at every press with the way to the switch.
    func screenAllowed() -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        let d = UserDefaults.standard
        if !d.bool(forKey: "askedScreen") {
            d.set(true, forKey: "askedScreen")
            CGRequestScreenCaptureAccess()
            return false
        }
        if alert(String(format: L("%@ needs screen access"), appName), L("Privacy & Security > Screen & System Audio Recording"),
                 [L("Open System Settings"), L("Cancel")]) == 0 {
            CGRequestScreenCaptureAccess()   // puts Pixlift back into that list after a reset, or after its entry was removed
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
        }
        return false
    }

    private nonisolated static func probeMicrophone() async -> MicProbe {
        await withCheckedContinuation { c in
            DispatchQueue.global(qos: .userInitiated).async {
                guard let device = AVCaptureDevice.default(for: .audio) else {
                    c.resume(returning: .noDevice)
                    return
                }
                let id = device.uniqueID
                switch AVCaptureDevice.authorizationStatus(for: .audio) {
                case .authorized: c.resume(returning: .authorized(id))
                case .notDetermined: c.resume(returning: .notDetermined(id))
                default: c.resume(returning: .denied)
                }
            }
        }
    }

    /// The microphone for a recording: macOS's question the first time; `.some(nil)` records the Mac's sound only,
    /// `nil` cancels the recording. CoreMediaIO's device scan runs off the main thread.
    func microphone() async -> String?? {
        switch await Self.probeMicrophone() {
        case .noDevice: return .some(nil)   // a Mac without one
        case .authorized(let id):
            UserDefaults.standard.removeObject(forKey: "withoutMicrophone")
            return .some(id)
        case .notDetermined(let id):
            let granted = await AVCaptureDevice.requestAccess(for: .audio)
            return .some(granted ? id : nil)
        case .denied:
            // Answered once, it holds until macOS allows the microphone: the same question stood before every recording.
            if UserDefaults.standard.bool(forKey: "withoutMicrophone") { return .some(nil) }
            switch alert(String(format: L("%@ needs microphone access"), appName), L("Privacy & Security > Microphone"),
                         [L("Open System Settings"), L("Record Without Microphone"), L("Cancel")]) {
            case 0: NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!); return nil
            case 1: UserDefaults.standard.set(true, forKey: "withoutMicrophone"); return .some(nil)
            default: return nil
            }
        }
    }

    /// An alert of the app's own or report()'s is open.
    var alertOpen: Bool { reportsOpen > 0 }
    /// Index of the button pressed. A press of any key while an alert is open does nothing.
    func alert(_ title: String, _ info: String, _ buttons: [String]) -> Int {
        reportsOpen += 1; blockingAlerts += 1
        defer { reportsOpen -= 1; blockingAlerts -= 1 }
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = title
        a.informativeText = info
        for b in buttons { a.addButton(withTitle: b) }
        a.window.level = .floating
        return a.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
    }

    // MARK: stills

    func still(_ kind: Still) {
        if kind == .area, selecting == .area, !alertOpen { return crosshair.pressedAgain(onScreen: onScreen) }
        guard !alertOpen, !terminating, !(interactive && kind != .screen), screenAllowed() else { return }
        if kind != .screen { interactive = true }
        if kind == .area { selecting = .area }
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("pixlift-\(UUID().uuidString).png")
        var counted = kind == .screen   // from here on the picture is somewhere on its way; one of a crosshair, once it is taken
        if counted { delivering += 1 }
        Task {
            defer { if counted { delivering -= 1 } }
            let taken = kind == .area ? await crosshair.select(kind.arguments, to: temp) : await screencapture(kind.arguments, to: temp)
            if kind != .screen {
                if taken { counted = true; delivering += 1 }
                interactive = false; selecting = nil
            }
            guard taken else {
                // Esc, which the whole screen has not: there the program failed (a full disk, a display just unplugged).
                if kind == .screen { report("\(appName): \(L("The screenshot was not saved"))", L("macOS made no picture.")) }
                return
            }
            // Bound for another disk it is copied there off the main thread, as a recording is: a slow one held every key.
            let date = Date()
            var near: URL?, refused: Error?
            let before = clipboard.pasteboard.changeCount
            shots += 1
            let shot = shots
            if let (folder, _) = destinations.folder(.shot) {
                do { near = try await MovieFile.bring(temp, to: folder, noted: false) } catch { refused = error }
            }
            // Something newer on the clipboard stays, but for an earlier screenshot of Pixlift's own that landed meanwhile.
            let count = clipboard.pasteboard.changeCount
            let copying = count == before || count == lastShot.count && lastShot.shot < shot
            defer { if near != nil { try? FileManager.default.removeItem(at: temp) } }
            do {
                try place(near ?? temp, .shot, date: date, ext: "png", refused: refused, copying: copying)
                if clipboard.pasteboard.changeCount != count { lastShot = (clipboard.pasteboard.changeCount, shot) }
                if !isRecording { AudioServicesPlaySystemSound(shutter) }
            } catch {
                try? FileManager.default.removeItem(at: near ?? temp)
                report("\(appName): \(L("The screenshot was not saved"))", "\(error)")
            }
        }
    }

    /// Saves and copies a finished capture as its kind's settings say (deliverCapture in destinations.swift: a folder
    /// that is gone or refuses the file falls back to the Desktop, then to the clipboard) and says what went wrong.
    func place(_ temp: URL, _ kind: Kind, date: Date, ext: String, refused: Error? = nil, copying: Bool = true) throws {
        let d = try deliverCapture(temp, kind, date: date, ext: ext, settings: destinations, clipboard: clipboard, files: clipboardFiles, refused: refused, copying: copying)
        clipboardFiles.sweep()
        // A screenshot that is only on the clipboard: no Copy button, it would replace it.
        if let p = d.problem { report("\(appName): \(p.title)", p.details, copy: d.file != nil) }
    }

    // MARK: recording

    /// `quiet`: without the microphone, and without macOS's question about it.
    func toggleRecording(quiet: Bool = false) {
        guard !terminating else { return }
        switch recordingState {
        case .idle:
            guard !alertOpen, screenAllowed() else { return }
            beginRecording(quiet: quiet)
        case .recording(let r, let started, _):
            beginStopping(r, started: started)
        case .starting, .stopping:
            return
        }
    }

    /// Record Selected Portion: Apple's crosshair, as for a screenshot, then a recording of the portion it took (Space
    /// there picks a window: the place where it stands is recorded). The picture is only asked where it was taken
    /// (portion.swift) and deleted. While a recording runs, this key ends it as the other one does: either key stops
    /// whichever of them started.
    func recordPortion(quiet: Bool = false) {
        guard case .idle = recordingState else { toggleRecording(); return }
        guard !alertOpen, !terminating, !interactive, screenAllowed() else { return }
        interactive = true
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("pixlift-\(UUID().uuidString).png")
        Task {
            let taken = await screencapture(Still.area.arguments, to: temp)
            interactive = false
            let portion = Portion.of(temp)
            try? FileManager.default.removeItem(at: temp)
            // Esc, a quit, or a recording started meanwhile by the other key or the control socket.
            guard taken, !terminating, !alertOpen, case .idle = recordingState else { return }
            guard let portion else {
                report("\(appName): \(L("The recording did not start"))", L("macOS did not say which portion was selected."))
                return
            }
            beginRecording(portion, quiet: quiet)
        }
    }

    private func beginRecording(_ portion: CGRect? = nil, quiet: Bool = false) {
        recordingGeneration += 1
        let gen = recordingGeneration
        // The display of the key's press: macOS's question about the microphone may open, and be answered, on another.
        let under = displayUnderPointer()
        let display = portion.flatMap(displayHolding) ?? (under.id, under.maxFPS)
        let task = Task { await self.startRecording(generation: gen, display: display, portion: portion, quiet: quiet) }
        recordingState = .starting(generation: gen, task: task)
    }

    private func startRecording(generation: UInt64, display: (id: CGDirectDisplayID, maxFPS: Int), portion: CGRect?, quiet: Bool) async {
        guard let micID = quiet ? .some(nil) : await microphone() else {
            if case .starting(generation, _) = recordingState { recordingState = .idle }
            return
        }
        if terminating {
            if case .starting(generation, _) = recordingState { recordingState = .idle }
            return
        }
        if stoppedGeneration == generation || cancelledGeneration == generation {   // before anything was recorded
            if case .starting(generation, _) = recordingState { recordingState = .idle }
            startKept()
            return
        }
        let temp = MovieFile.temporary()
        let started = Date()
        systemStopReason = nil
        let recorder = Recorder(file: temp, stoppedBySystem: { [weak self] reason in
            Task { @MainActor in self?.handleSystemStop(generation: generation, reason: reason) }
        }, microphone: { [weak self] gone in
            Task { @MainActor in self?.microphoneTrouble(gone: gone) }
        })
        do {
            let endedEarly = try await recorder.start(display: display.id, portion: portion, maxFPS: display.maxFPS, microphoneID: micID)
            if endedEarly || terminating || systemStoppedGeneration == generation || cancelledGeneration == generation || stoppedGeneration == generation {
                let stopTask = beginStopping(recorder, started: started, keep: cancelledGeneration != generation, ended: systemStopReason)
                await stopTask.value
            } else {
                recordingState = .recording(recorder: recorder, started: started, generation: generation)
            }
        } catch {
            try? FileManager.default.removeItem(at: temp)
            if case .starting(generation, _) = recordingState { recordingState = .idle }
            if !terminating {
                report("\(appName): \(L("The recording did not start"))", "\(error)")
            }
        }
    }

    /// Stops the running recording, whoever started it (the key, a program over the socket): no file in its place, nothing
    /// on the clipboard; what was recorded goes to the Trash. While it is still starting, the start is let finish and then
    /// dropped the same way.
    func cancelRecording() {
        switch recordingState {
        case .recording(let r, let started, _):
            beginStopping(r, started: started, keep: false)
        case .starting(let gen, _):
            cancelledGeneration = gen
        case .idle, .stopping:
            return
        }
    }

    /// The microphone gives nothing while the recording runs: heard now, when it can still be plugged in or turned on. The alert
    /// waits for the end (deliverRecording): shown now it would stand in the picture.
    private func microphoneTrouble(gone: Bool) {
        guard isRecording else { return }
        NSSound.beep()
    }

    private func handleSystemStop(generation: UInt64, reason: String?) {
        switch recordingState {
        case .starting(let current, _) where current == generation:
            systemStoppedGeneration = generation
            systemStopReason = reason
        case .recording(let r, let started, let current) where current == generation:
            if reason != nil { NSSound.beep() }   // now: the saving may take minutes, and the person thinks it still records
            beginStopping(r, started: started, ended: reason)
        default:
            break
        }
    }

    /// A recording cut short (Pixlift crashed or was killed) left its movie in Pixlift's Recordings folder, playable up to its
    /// last 10-second fragment (MovieFile). At the next launch, it is delivered as MP4 under the time it started: to the recordings folder, or the Desktop when that folder is
    /// gone or recordings are not saved to one; never to the clipboard, which the person may be using by then. A movie
    /// with nothing readable in it is deleted when it is small (killed before its first fragment), else put in the Trash.
    private func recoverRecordings() {
        let movies = MovieFile.leftovers()
        if let untold = UserDefaults.standard.stringArray(forKey: "untold"), let title = untold.first {
            UserDefaults.standard.removeObject(forKey: "untold")
            report("\(appName): \(title)", untold.dropFirst().joined(separator: "\n"))
        }
        MovieFile.removeHalfCopy()
        Task.detached(priority: .utility) { MovieFile.removeOldPictures() }
        guard !movies.isEmpty else { return }
        Task {
            var kept: [String] = [], lost: [String] = []
            for left in movies {
                let date = MovieFile.created(left)
                guard let mov = MovieFile.claim(left) else { continue }   // another copy took it
                var file = mov, ext = mov.pathExtension
                if ext == "mov", let mp4 = try? await MovieFile.mp4(from: mov) {
                    file = mp4; ext = "mp4"
                } else if !(await MovieFile.readable(mov)) {
                    if let where_ = MovieFile.dropUnreadable(mov) { lost.append(where_) }
                    continue
                }
                var folder = destinations.folder(.video)?.url ?? desktop, near: URL?
                do { near = try await MovieFile.bring(file, to: folder) } catch { folder = desktop }
                let saved = (try? deliver(near ?? file, to: folder, date: date, ext: ext)) ?? (try? deliver(file, to: desktop, date: date, ext: ext))
                if let near { try? FileManager.default.removeItem(at: saved == nil ? near : file) }
                if let saved { kept.append(saved.path) } else { lost.append(file.path) }
            }
            if !kept.isEmpty { report("\(appName): \(L("A recording cut short was saved"))", kept.joined(separator: "\n")) }
            if !lost.isEmpty { report("\(appName): \(L("A recording cut short could not be saved"))", lost.joined(separator: "\n")) }
        }
    }

    /// `ended`: macOS ended the recording, for this reason, and not the person.
    @discardableResult
    private func beginStopping(_ recorder: Recorder, started: Date, keep: Bool = true, ended: String? = nil) -> Task<Void, Never> {
        let task = Task { await self.finishRecording(recorder, started: started, keep: keep, ended: ended) }
        recordingState = .stopping(task: task)
        return task
    }

    /// The state is idle again before the person is told anything: an alert may wait for hours, and until then the Mac was
    /// kept awake and nothing could record. A quit waits for no click: what there is to tell is told at the next launch.
    private func finishRecording(_ recorder: Recorder, started: Date, keep: Bool, ended: String?) async {
        let notes = await deliverRecording(recorder, started: started, keep: keep, ended: ended)
        recordingState = .idle
        if terminating {
            if let first = notes.first { UserDefaults.standard.set([first.title] + notes.map(\.details), forKey: "untold") }
            return
        }
        for n in notes { report("\(appName): \(n.title)", n.details) }
        startKept()
    }

    /// The `start` that came while a recording was being saved, or was cancelled before it began.
    private func startKept() {
        guard startWhenIdle, !terminating, case .idle = recordingState else { return }
        startWhenIdle = false
        if screenAllowed() { beginRecording() }
    }

    private func deliverRecording(_ recorder: Recorder, started: Date, keep: Bool, ended: String?) async -> [(title: String, details: String)] {
        var notes: [(title: String, details: String)] = []
        do {
            guard keep else {
                try? await recorder.stop()   // finished first, so no writer still holds the file
                await trash(recorder.file, started: started)
                return []
            }
            // A recording that failed (a full disk, an encoder fault) is delivered up to its last fragment, and the fault
            // said after it.
            var cut: Error?
            do { try await recorder.stop() } catch {
                guard await MovieFile.readable(recorder.file) else { throw error }
                cut = error
            }
            // Delivered as MP4; a movie that will not convert is delivered as the movie itself rather than lost.
            var file = recorder.file
            do { file = try await MovieFile.mp4(from: recorder.file) } catch { notes.append((L("The recording was saved as a QuickTime movie"), error.localizedDescription)) }
            var near: URL?, refused: Error?
            if let (folder, _) = destinations.folder(.video) {
                do { near = try await MovieFile.bring(file, to: folder) } catch { refused = error }
            }
            do {
                let d = try deliverCapture(near ?? file, .video, date: started, ext: file.pathExtension, settings: destinations, clipboard: clipboard, files: clipboardFiles, refused: refused)
                clipboardFiles.sweep()
                if let p = d.problem { notes.append(p) }
                if near != nil { try? FileManager.default.removeItem(at: file) }
            } catch {
                // No folder, no Desktop, no clipboard took it: it stays where it is, and the next launch tries again
                // (recoverRecordings).
                if let near { try? FileManager.default.removeItem(at: near) }
                return [(L("The recording was not saved"), "\(error)\n\(file.path)")]
            }
            // What the person can't see in the file until it is too late to record again.
            if let cut {
                notes.append((L("The recording was cut short"), "\(cut)"))
            } else if let ended {
                notes.append((L("The recording was cut short"), "\(L("macOS ended it:")) \(ended)"))
            } else if recorder.endedWithoutMicrophone {
                notes.append((L("The microphone was disconnected"), L("The rest of the recording has the Mac’s sound only.")))
            } else if recorder.microphoneSilent {
                notes.append((L("The microphone gave no sound"), L("The recording has the Mac’s sound only.")))
            }
            return notes
        } catch {
            let left = MovieFile.dropUnreadable(recorder.file)
            try? FileManager.default.removeItem(at: recorder.file.deletingPathExtension().appendingPathExtension("mp4"))
            if stoppedGeneration == recordingGeneration, (error as NSError).domain == "Pixlift", (error as NSError).code == 3 { return [] }   // `start` and `stop` at once: nothing was recorded, as asked
            return [(L("The recording was not saved"), "\(error)" + (left.map { "\n" + $0 } ?? ""))]
        }
    }

    /// A cancelled recording goes to the Trash under the name it would have had, as the movie it was written as and straight
    /// from where it was written: no conversion, no copy to another disk, no moment in the person's folder, so there is
    /// nothing to wait for and nothing to fail. Without a Trash, or with nothing recorded, it is deleted.
    private func trash(_ movie: URL, started: Date) async {
        defer { try? FileManager.default.removeItem(at: movie) }
        guard await MovieFile.readable(movie),
              let named = try? deliver(movie, to: movie.deletingLastPathComponent(), date: started, ext: movie.pathExtension) else { return }
        do { try FileManager.default.trashItem(at: named, resultingItemURL: nil) } catch { try? FileManager.default.removeItem(at: named) }
    }

    // MARK: text and colour

    func text() {
        if selecting == .text, !alertOpen { return crosshair.pressedAgain(onScreen: onScreen) }
        guard !alertOpen, !terminating, !interactive, screenAllowed() else { return }
        interactive = true
        selecting = .text
        Task {
            let image = await captureSelection(crosshair)
            readingText += 1
            defer { readingText -= 1 }
            // Free for the next key as soon as the crosshair is gone: reading may take a while, just after launch above all.
            interactive = false
            selecting = nil
            guard let image else { return }   // Esc
            // A slow reading must not land over what was copied after its picture was taken: a newer Copy Text takes its
            // place, and any other copy stays (with the beep, since the text asked for is nowhere).
            textSession += 1
            let mine = textSession, before = clipboard.pasteboard.changeCount
            let read = await engine.text(of: image)
            guard mine == textSession else { return }
            guard clipboard.pasteboard.changeCount == before else { if !isRecording { NSSound.beep() }; return }
            switch read {
            case .success(let text) where text.isEmpty:
                // Nothing there to read: said, or the next paste puts in what was copied before.
                if !isRecording { NSSound.beep() }
            case .success(let text):
                clipboard.pasteboard.clearContents()
                clipboard.pasteboard.setString(text, forType: .string)
            case .failure(let e):
                report("\(appName): \(L("OCR failed"))", "\(e)")
            }
        }
    }

    /// Apple's colour loupe, no permission. A click copies "#RRGGBB" in sRGB, as #HEX does (its notes: hex/main.swift).
    func colour() {
        samplerSession += 1
        let mine = samplerSession
        sampler.show { [weak self] color in
            DispatchQueue.main.async {
                guard let self, mine == self.samplerSession, let color, let hex = App.hex(color) else { return }
                self.clipboard.pasteboard.clearContents()
                self.clipboard.pasteboard.setString(hex, forType: .string)
            }
        }
    }

    static func hex(_ color: NSColor) -> String? {
        guard let c = color.usingColorSpace(.extendedSRGB) else { return nil }
        let v = [c.redComponent, c.greenComponent, c.blueComponent].map { max(0, min(255, Int(($0 * 255).rounded()))) }
        return String(format: "#%02X%02X%02X", v[0], v[1], v[2])
    }
}
