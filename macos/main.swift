import AppKit
import UniformTypeIdentifiers
import Carbon
import ServiceManagement

// Hardware virtual key codes, in logical F1...F12 order.
let functionKeys: [UInt32] = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111]
let signature: OSType = 0x4B434C52

struct Assignment: Codable {
    let index: Int
    let bundle: String
    let path: String?
    var url: URL? {
        if let path, Bundle(url: URL(fileURLWithPath: path))?.bundleIdentifier == bundle {
            return URL(fileURLWithPath: path)
        }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle)
    }
}

final class Launcher: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 470, height: 230),
                          styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
    let title = NSTextField(labelWithString: "")
    let status = NSTextField(wrappingLabelWithString: "")
    var target = Assignment(index: 0, bundle: "com.spotify.client", path: nil)
    var saved: Assignment?
    var registration: EventHotKeyRef?
    var handler: EventHandlerRef?
    var monitor: Any?
    var pending: UInt16?
    var held = false
    var listening = false
    var hintTimer: Timer?
    var currentID: UInt32 = 0
    let store = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Keycap Launcher/assignment.json")
    var targetName: String {
        target.url?.deletingPathExtension().lastPathComponent ?? (target.bundle == "com.spotify.client" ? "Spotify" : target.bundle)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        let appItem = NSMenuItem()
        menu.addItem(appItem)
        let actions = NSMenu()
        actions.addItem(withTitle: "Show Setup", action: #selector(show), keyEquivalent: ",").target = self
        actions.addItem(withTitle: "Launch at Login", action: #selector(toggleLogin(_:)), keyEquivalent: "").target = self
        actions.addItem(withTitle: "Quit Keycap Launcher", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = actions
        NSApp.mainMenu = menu

        window.delegate = self
        window.title = "Keycap Launcher"
        window.isReleasedWhenClosed = false
        title.font = .boldSystemFont(ofSize: 20)
        let choose = NSButton(title: "Choose App…", target: self, action: #selector(pick))
        let bind = NSButton(title: "Set Up Key", target: self, action: #selector(record))
        let undo = NSButton(title: "Remove Assignment", target: self, action: #selector(remove))
        let buttons = NSStackView(views: [choose, bind, undo])
        let stack = NSStackView(views: [title, status, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        let content = window.contentView!
        content.addSubview(stack)
        NSLayoutConstraint.activate([stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 22),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -22),
            stack.centerYAnchor.constraint(equalTo: content.centerYAnchor)])
        var types = [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
                     EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))]
        let result = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var hotkey = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                nil, MemoryLayout<EventHotKeyID>.size, nil, &hotkey) == noErr, hotkey.signature == signature else {
                return OSStatus(eventNotHandledErr)
            }
            let owner = Unmanaged<Launcher>.fromOpaque(context).takeUnretainedValue()
            guard hotkey.id == owner.currentID else { return noErr }
            if GetEventKind(event) == UInt32(kEventHotKeyReleased) { owner.held = false }
            else if !owner.held {
                owner.held = true
                if owner.listening && owner.window.isKeyWindow, let saved = owner.saved { owner.assign(saved.index) }
                else if let saved = owner.saved { owner.launch(saved) }
            }
            return noErr
        }, 2, &types, Unmanaged.passUnretained(self).toOpaque(), &handler)
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            guard let self, self.listening, self.window.isKeyWindow else { return event }
            if event.type == .keyUp {
                guard self.pending == event.keyCode, let index = functionKeys.firstIndex(of: UInt32(event.keyCode)) else { return event }
                self.pending = nil
                self.assign(index)
                return nil
            }
            self.hintTimer?.invalidate()
            if event.keyCode == 53 { self.cancelSetup(); return nil }
            guard event.modifierFlags.intersection([.command,.control,.option,.shift]).isEmpty,
                  functionKeys.contains(UInt32(event.keyCode)) else {
                self.status.stringValue = "Press a function key (F1–F12) on its own. Esc cancels."
                return event
            }
            if !event.isARepeat { self.pending = event.keyCode }
            return nil
        }
        title.stringValue = "Open Spotify with a key"
        status.stringValue = "Choose Set Up Key, then press the key wearing your cap."
        if FileManager.default.fileExists(atPath: store.path) {
            do {
                let assignment = try JSONDecoder().decode(Assignment.self, from: Data(contentsOf: store))
                guard functionKeys.indices.contains(assignment.index) else { throw CocoaError(.fileReadCorruptFile) }
                target = assignment
                saved = assignment
                registration = try register(assignment.index, id: 1)
                currentID = 1
                displayAssignment()
            } catch { status.stringValue = "Couldn’t restore the key. \(error.localizedDescription)" }
        }
        if result != noErr { status.stringValue = "Keyboard setup failed. Quit and reopen the launcher."; bind.isEnabled = false }
        actions.item(at: 1)?.state = SMAppService.mainApp.status == .enabled ? .on : .off
        window.center()
        if !CommandLine.arguments.contains("--background") { show() }
    }

    func register(_ index: Int, id: UInt32) throws -> EventHotKeyRef {
        var ref: EventHotKeyRef?
        let result = RegisterEventHotKey(functionKeys[index], 0, EventHotKeyID(signature: signature, id: id),
                                          GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &ref)
        guard result == noErr, let ref else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(result), userInfo: [NSLocalizedDescriptionKey: "F\(index + 1) is unavailable. Try another position."])
        }
        return ref
    }

    func assign(_ index: Int) {
        hintTimer?.invalidate()
        let next = Assignment(index: index, bundle: target.bundle, path: target.path)
        let reuse = registration != nil && saved?.index == index
        var candidate: EventHotKeyRef?
        do {
            if !reuse { candidate = try register(index, id: currentID &+ 1) }
            try FileManager.default.createDirectory(at: store.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(next).write(to: store, options: .atomic)
        } catch {
            if let candidate { UnregisterEventHotKey(candidate) }
            status.stringValue = error.localizedDescription
            return
        }
        if let candidate {
            if let registration { UnregisterEventHotKey(registration) }
            registration = candidate
            currentID &+= 1
            held = false
        }
        saved = next
        listening = false
        displayAssignment()
        launch(next)
    }

    func displayAssignment() {
        guard let saved else { return }
        title.stringValue = saved.url?.deletingPathExtension().lastPathComponent ?? saved.bundle
        status.stringValue = "F\(saved.index + 1) opens this app across keyboards. Remove the assignment to restore the key."
    }

    func launch(_ assignment: Assignment) {
        guard let url = assignment.url else {
            status.stringValue = "The assigned app is missing. Choose an installed app and set up the key again."
            show(); return
        }
        NSWorkspace.shared.openApplication(at: url, configuration: .init()) { _, error in
            if let error { DispatchQueue.main.async { self.status.stringValue = error.localizedDescription; self.show() } }
        }
    }

    func cancelSetup() {
        hintTimer?.invalidate()
        pending = nil
        if listening { status.stringValue = "Setup canceled." }
        listening = false
    }

    func windowDidResignKey(_ notification: Notification) { cancelSetup() }

    @objc func record() {
        cancelSetup()
        guard target.url != nil else { status.stringValue = "Install \(targetName) or choose an installed app."; return }
        pending = nil
        listening = true
        status.stringValue = "Put on the \(targetName) cap and press it. Esc cancels."
        hintTimer = Timer.scheduledTimer(withTimeInterval: 6, repeats: false) { [weak self] _ in
            guard let self, self.listening, self.window.isKeyWindow else { return }
            self.status.stringValue = "Did the screen brightness or volume change? Hold Fn (🌐) and press the same key again. Esc cancels."
        }
    }
    @objc func pick() {
        cancelSetup()
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.applicationBundle]
        guard panel.runModal() == .OK, let url = panel.url, let bundle = Bundle(url: url)?.bundleIdentifier else { return }
        target = Assignment(index: 0, bundle: bundle, path: url.path)
        title.stringValue = "Open \(targetName) with a key"
        record()
    }
    @objc func remove() {
        cancelSetup()
        do {
            if FileManager.default.fileExists(atPath: store.path) { try FileManager.default.removeItem(at: store) }
        } catch { status.stringValue = error.localizedDescription; return }
        if let registration { UnregisterEventHotKey(registration) }
        registration = nil; saved = nil; listening = false; held = false
        status.stringValue = "Assignment removed. The key is available again."
    }
    @objc func toggleLogin(_ item: NSMenuItem) {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
            item.state = SMAppService.mainApp.status == .enabled ? .on : .off
            if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        } catch { status.stringValue = error.localizedDescription; show() }
    }
    @objc func show() { window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true) }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { show(); return true }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

let app = NSApplication.shared
let delegate = Launcher()
app.setActivationPolicy(.regular)
app.delegate = delegate
app.run()
