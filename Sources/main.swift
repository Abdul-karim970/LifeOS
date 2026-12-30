import AppKit
import WebKit

final class LifeOSApp: NSObject, NSApplicationDelegate, WKUIDelegate, WKNavigationDelegate, WKScriptMessageHandler {
    private var window: NSWindow!
    private var webView: WKWebView!
    private var reminderScheduler: ReminderScheduler!
    private var stateURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("LifeOS", isDirectory: true).appendingPathComponent("workspace.json")
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        let bridge = configuration.userContentController
        bridge.add(self, name: "lifeos")
        if let data = try? Data(contentsOf: stateURL),
           let object = try? JSONSerialization.jsonObject(with: data),
           object is [String: Any] {
            let base64 = data.base64EncodedString()
            let script = "try { window.__lifeosInitialState = JSON.parse(new TextDecoder().decode(Uint8Array.from(atob('\(base64)'), c => c.charCodeAt(0)))); } catch (_) {}"
            bridge.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        webView = WKWebView(frame: .zero, configuration: configuration)
        webView.uiDelegate = self
        webView.navigationDelegate = self
        webView.allowsBackForwardNavigationGestures = false

        let size = NSSize(width: 1320, height: 860)
        window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        // The normal native title bar and traffic lights remain visible; the canvas starts immediately below.
        window.styleMask.remove(.fullSizeContentView)
        window.title = "LifeOS"
        window.titleVisibility = .visible
        window.minSize = NSSize(width: 780, height: 510)
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.fullScreenPrimary]
        window.backgroundColor = NSColor(calibratedRed: 0.94, green: 0.96, blue: 0.95, alpha: 1)
        window.contentView = webView
        window.setFrameAutosaveName("LifeOSMainWindow")
        if !window.setFrameUsingName("LifeOSMainWindow") {
            if let screen = NSScreen.main {
                let available = screen.visibleFrame
                window.setContentSize(NSSize(width: min(size.width, available.width - 40),
                                               height: min(size.height, available.height - 65)))
            }
            window.center()
        }
        reminderScheduler = ReminderScheduler { [weak self] message in
            guard let self = self, let bytes = try? JSONSerialization.data(withJSONObject: [message]),
                  let args = String(data: bytes, encoding: .utf8) else { return }
            self.js("toast(..."+args+")")
        }
        if let saved = try? Data(contentsOf: stateURL) { reminderScheduler.loadWorkspace(saved) }
        reminderScheduler.requestPermission(report: false)
        installMenu()
        guard let html = Bundle.main.url(forResource: "LifeOS", withExtension: "html") else {
            NSAlert(error: NSError(domain: "LifeOS", code: 1, userInfo: [NSLocalizedDescriptionKey:"The bundled workspace is missing. Rebuild LifeOS using the supplied build script."])).runModal()
            NSApplication.shared.terminate(nil)
            return
        }
        webView.loadFileURL(html, allowingReadAccessTo: html.deletingLastPathComponent())
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        reminderScheduler?.refresh()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    private func installMenu() {
        let main = NSMenu()
        NSApp.mainMenu = main
        let appItem = NSMenuItem(); main.addItem(appItem)
        let app = NSMenu(); appItem.submenu = app
        app.addItem(withTitle: "About LifeOS", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Hide LifeOS", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Quit LifeOS", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let fileItem = NSMenuItem(); main.addItem(fileItem)
        let file = NSMenu(title: "File"); fileItem.submenu = file
        menuItem(file, "Quick Add", #selector(quickAdd(_:)), "n")
        menuItem(file, "Export Backup…", #selector(exportBackup(_:)), "e")
        menuItem(file, "Restore Backup…", #selector(restoreBackup(_:)), "i")
        let remindersItem = NSMenuItem(); main.addItem(remindersItem)
        let remindersMenu = NSMenu(title: "Reminders"); remindersItem.submenu = remindersMenu
        menuItem(remindersMenu, "Enable Notifications", #selector(enableNotifications(_:)), "")
        menuItem(remindersMenu, "Test Notification (5 seconds)", #selector(testNotification(_:)), "")

        let editItem = NSMenuItem(); main.addItem(editItem)
        let edit = NSMenu(title: "Edit"); editItem.submenu = edit
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: Selector("cut:"), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: Selector("copy:"), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: Selector("paste:"), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: Selector("selectAll:"), keyEquivalent: "a")

        let viewItem = NSMenuItem(); main.addItem(viewItem)
        let view = NSMenu(title: "View"); viewItem.submenu = view
        menuItem(view, "Toggle Sidebar", #selector(toggleSidebar(_:)), "\\")
        menuItem(view, "Search", #selector(search(_:)), "k")
        menuItem(view, "Current Plan", #selector(today(_:)), "1")
        let full = view.addItem(withTitle: "Enter Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        full.keyEquivalentModifierMask = [.command, .control]
        let windowItem = NSMenuItem(); main.addItem(windowItem)
        let windowMenu = NSMenu(title: "Window"); windowItem.submenu = windowMenu
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        NSApp.windowsMenu = windowMenu
    }

    private func menuItem(_ menu: NSMenu, _ title: String, _ action: Selector, _ key: String) {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
        item.target = self
    }

    private func js(_ source: String) { webView?.evaluateJavaScript(source, completionHandler: nil) }
    @objc private func quickAdd(_ sender: Any?) { js("window.lifeOSNative?.quickAdd()") }
    @objc private func search(_ sender: Any?) { js("window.lifeOSNative?.showSearch()") }
    @objc private func toggleSidebar(_ sender: Any?) { js("window.lifeOSNative?.toggleSidebar()") }
    @objc private func exportBackup(_ sender: Any?) { js("window.lifeOSNative?.backup()") }
    @objc private func restoreBackup(_ sender: Any?) { js("window.lifeOSNative?.restore()") }
    @objc private func today(_ sender: Any?) { js("window.lifeOSNative?.go('Today')") }
    @objc private func enableNotifications(_ sender: Any?) { reminderScheduler?.requestPermission() }
    @objc private func testNotification(_ sender: Any?) { reminderScheduler?.requestPermission(test: true) }

    // A filesystem queue shared only with the current macOS account. No TCP listener.
    private var trainingTimer: Timer?
    private var pendingTraining: (id: String, file: URL, since: Date)?
    private var trainingRoot: URL {
        stateURL.deletingLastPathComponent().appendingPathComponent("TrainingInbox", isDirectory: true)
    }
    private func pollTraining() {
        if let pending = pendingTraining {
            if Date().timeIntervalSince(pending.since) < 12 { return }
            pendingTraining = nil
        }
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: trainingRoot, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let candidates = try fm.contentsOfDirectory(at: trainingRoot, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles])
            for file in candidates.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                let id = file.deletingPathExtension().lastPathComponent
                let attributes = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                guard file.pathExtension == "json", validDotID(id), attributes?.isRegularFile == true, attributes?.isSymbolicLink != true else { continue }
                guard let data = try? Data(contentsOf: file), data.count <= 1_000_000,
                      let payload = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                      payload["id"] as? String == id else {
                    rejectTraining(file); continue
                }
                pendingTraining = (id, file, Date())
                let source = "window.lifeOSNative?.importTrainingRun(JSON.parse(new TextDecoder().decode(Uint8Array.from(atob('" + data.base64EncodedString() + "'), c=>c.charCodeAt(0)))))"
                webView.evaluateJavaScript(source) { [weak self] value, error in
                    guard let self = self, self.pendingTraining?.id == id else { return }
                    if error == nil, value as? String == "accepted" { return }
                    if value as? String == "invalid" { self.rejectTraining(file) }
                    self.pendingTraining = nil
                }
                return
            }
        } catch { /* The tracker must never prevent the rest of LifeOS from working. */ }
    }
    private func rejectTraining(_ file: URL) {
        let fm = FileManager.default
        let rejected = trainingRoot.appendingPathComponent("Rejected", isDirectory: true)
        try? fm.createDirectory(at: rejected, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? fm.moveItem(at: file, to: rejected.appendingPathComponent(file.lastPathComponent))
    }
    private func finishTraining(_ body: [String: Any]) {
        guard let id = body["requestId"] as? String, let pending = pendingTraining, pending.id == id,
              let payload = body["data"] as? String, let data = payload.data(using: .utf8),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              object["plan"] is [String: Any], object["training"] is [[String: Any]] else { return }
        do {
            try FileManager.default.createDirectory(at: stateURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: stateURL, options: .atomic)
            // Delete only the consumed inbox envelope after durable save; duplicate IDs replay safely.
            try FileManager.default.removeItem(at: pending.file)
        } catch {
            js("toast('Training run could not be saved. It will retry automatically.')")
        }
        pendingTraining = nil
    }

    private var dotTimer: Timer?
    private var pendingDot: (id: String, since: Date)?
    private var dotRoot: URL { stateURL.deletingLastPathComponent().appendingPathComponent("Dot", isDirectory: true) }
    private func dotDir(_ name: String) -> URL { dotRoot.appendingPathComponent(name, isDirectory: true) }
    private func dotFile(_ folder: String, _ id: String) -> URL { dotDir(folder).appendingPathComponent(id + ".json") }
    private func validDotID(_ id: String) -> Bool { UUID(uuidString: id) != nil && id.count == 36 }
    private func makeDotDirectories() throws {
        for folder in [dotRoot, dotDir("requests"), dotDir("processing"), dotDir("responses")] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
        }
    }
    private func respondDot(_ id: String, _ result: [String: Any]) {
        guard validDotID(id) else { return }
        do {
            let payload = try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys])
            let target = dotFile("responses", id)
            try payload.write(to: target, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
            try? FileManager.default.removeItem(at: dotFile("processing", id))
        } catch { js("toast('Dot reply could not be written.')") }
        if pendingDot?.id == id { pendingDot = nil }
    }
    private func pollDot() {
        let fm = FileManager.default
        guard fm.fileExists(atPath: dotRoot.appendingPathComponent("enabled").path) else { return }
        if let job = pendingDot {
            if Date().timeIntervalSince(job.since) > 55 {
                respondDot(job.id, ["ok": false, "error": "Operation outcome uncertain. Inspect current records before trying again."])
            }
            return
        }
        do {
            try makeDotDirectories()
            let files = try fm.contentsOfDirectory(at: dotDir("requests"), includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles])
            for file in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                let id = file.deletingPathExtension().lastPathComponent
                guard file.pathExtension == "json", validDotID(id), (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
                let processing = dotFile("processing", id)
                guard !fm.fileExists(atPath: processing.path), !fm.fileExists(atPath: dotFile("responses", id).path) else { continue }
                // Claim the request atomically before invoking the UI. An interrupted request is never replayed.
                do { try fm.moveItem(at: file, to: processing) } catch { continue }
                guard let data = try? Data(contentsOf: processing), data.count <= 100_000,
                      let req = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                      req["id"] as? String == id,
                      let expiry = (req["expires"] as? NSNumber)?.doubleValue,
                      expiry > Date().timeIntervalSince1970,
                      req["command"] is [String: Any] else {
                    respondDot(id, ["ok": false, "error": "Invalid or expired request."])
                    continue
                }
                pendingDot = (id, Date())
                let source = "window.lifeOSNative?.handleDotCommand(JSON.parse(new TextDecoder().decode(Uint8Array.from(atob('" + data.base64EncodedString() + "'), c=>c.charCodeAt(0)))))"
                webView.evaluateJavaScript(source) { [weak self] value, error in
                    guard let self = self, self.pendingDot?.id == id else { return }
                    if let status = value as? String, status == "accepted", error == nil { return }
                    if let status = value as? String, status == "busy", error == nil {
                        self.pendingDot = nil
                        do { try fm.moveItem(at: processing, to: file) }
                        catch { self.respondDot(id, ["ok": false, "error": "Unable to requeue busy request."]) }
                    } else {
                        self.respondDot(id, ["ok": false, "error": "LifeOS command interface unavailable. Check the installed app version."])
                    }
                }
                break
            }
        } catch { /* A missing/disabled queue must not interfere with ordinary desktop use. */ }
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        dotTimer?.invalidate()
        dotTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.pollDot() }
        trainingTimer?.invalidate()
        trainingTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.pollTraining() }
    }
    private func finishDotMessage(_ body: [String: Any]) {
        guard let id = body["requestId"] as? String, pendingDot?.id == id, validDotID(id),
              let resultString = body["result"] as? String, let resultData = resultString.data(using: .utf8),
              var result = (try? JSONSerialization.jsonObject(with: resultData)) as? [String: Any] else { return }
        if result["ok"] as? Bool == true && result["changed"] as? Bool == true {
            do {
                guard let payload = body["data"] as? String, let data = payload.data(using: .utf8),
                      let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                      object["plan"] is [String: Any] else { throw NSError(domain: "LifeOS", code: 3) }
                try FileManager.default.createDirectory(at: stateURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: stateURL, options: .atomic)
                reminderScheduler?.loadWorkspace(data)
            } catch {
                result = ["ok": false, "error": "Workspace save failed. The change may still be visible in memory. Export a backup and inspect before retrying."]
                js("toast('Dot change could not be saved. Export a backup.')")
            }
        }
        respondDot(id, result)
    }

    // The native bridge stores the user's workspace in a private local JSON file.
    // No local server, network request, or account is needed.
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "lifeos", message.frameInfo.isMainFrame,
              let body = message.body as? [String: Any],
              let action = body["action"] as? String else { return }
        if action == "dotResult" { finishDotMessage(body); return }
        if action == "trainingResult" { finishTraining(body); return }
        guard let payload = body["data"] as? String,
              let data = payload.data(using: .utf8),
              let validated = try? JSONSerialization.jsonObject(with: data),
              validated is [String: Any] else { return }
        if action == "save" {
            do {
                try FileManager.default.createDirectory(at: stateURL.deletingLastPathComponent(),
                                                        withIntermediateDirectories: true)
                try data.write(to: stateURL, options: .atomic)
                reminderScheduler?.loadWorkspace(data)
            } catch {
                js("toast('Could not save locally. Export a backup before closing.')")
            }
        } else if action == "export" {
            let panel = NSSavePanel()
            panel.title = "Export LifeOS Backup"
            panel.nameFieldStringValue = (body["name"] as? String) ?? "LifeOS-backup.json"
            panel.canCreateDirectories = true
            panel.allowedFileTypes = ["json"]
            panel.beginSheetModal(for: window) { [weak self] result in
                guard result == .OK, let destination = panel.url else { return }
                do { try data.write(to: destination, options: .atomic) }
                catch { self?.showError(error) }
            }
        }
    }

    private func showError(_ error: Error) { NSAlert(error: error).runModal() }

    // Use native macOS dialogs for the existing app's rename, confirm and import workflows.
    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let alert = NSAlert(); alert.messageText = message; alert.addButton(withTitle: "OK")
        alert.beginSheetModal(for: window) { _ in completionHandler() }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let alert = NSAlert(); alert.messageText = message
        alert.addButton(withTitle: "OK"); alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { completionHandler($0 == .alertFirstButtonReturn) }
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
                 defaultText: String?, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (String?) -> Void) {
        let alert = NSAlert(); alert.messageText = prompt
        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 25))
        input.stringValue = defaultText ?? ""; alert.accessoryView = input
        alert.addButton(withTitle: "OK"); alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = input
        alert.beginSheetModal(for: window) { result in
            completionHandler(result == .alertFirstButtonReturn ? input.stringValue : nil)
        }
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.beginSheetModal(for: window) { result in
            completionHandler(result == .OK ? panel.urls : nil)
        }
    }

    // Keep navigation inside the bundled offline UI.
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let url = navigationAction.request.url
        decisionHandler(url?.isFileURL == true || url?.scheme == "about" ? .allow : .cancel)
    }
}

let app = NSApplication.shared
let delegate = LifeOSApp()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
