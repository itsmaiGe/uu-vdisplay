import AppKit
import Carbon.HIToolbox
import Combine
import ServiceManagement
import SwiftUI

weak var sharedController: Controller?

final class Controller: NSObject, NSApplicationDelegate, NSPopoverDelegate, ObservableObject {
    let objectWillChange = ObservableObjectPublisher()
    private let defaults = UserDefaults.standard, detector = UUDetector(), store = DeviceStore(), panelState = PanelState()
    private var statusItem: NSStatusItem!, holder: Process?, runningResolution: Resolution?, autoTimer: Timer?, popover: NSPopover?
    private var holderStarted = Date.distantPast, popoverClosedAt = Date.distantPast
    private var activeTicks = 0, idleTicks = 0, sawSession = false, suppressed = false, failedThisSession = false
    private var hotKeyRef: EventHotKeyRef?, hotKeyHandler: EventHandlerRef?

    var resolution: Resolution? { store.selected?.resolution }
    var displayName: String { store.selected?.displayName ?? "未选择设备" }
    var isOn: Bool { holder?.isRunning == true }
    var hasDevices: Bool { !store.devices.isEmpty }
    var launchAtLogin: Bool { SMAppService.mainApp.status == .enabled }
    var autoUU: Bool { get { defaults.bool(forKey: "autoUU") } set { defaults.set(newValue, forKey: "autoUU") } }
    var statusText: String {
        if isOn, let r = runningResolution ?? resolution { return "已开启 · 界面 \(r.width / 2)×\(r.height / 2)" }
        return hasDevices ? "未开启" : "请先添加设备"
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        DisplayGuard.restorePending()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let b = statusItem.button { b.target = self; b.action = #selector(statusItemClicked); b.sendAction(on: [.leftMouseUp, .rightMouseUp]) }
        store.onChange = { [weak self] in self?.deviceChanged() }
        registerHotKey(); updateAutoTimer(); updateIcon()
        Log.write("程序启动 \(displayName) \(resolution?.label ?? "") 自动=\(autoUU)")
        if store.devices.isEmpty { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.showPanel(page: .add) } }
    }

    func applicationWillTerminate(_ notification: Notification) { stop() }

    func start() {
        guard !isOn, let exe = Bundle.main.executableURL else { return }
        guard let r = resolution else { Log.write("未添加设备，无法开启"); return }
        let p = Process(); p.executableURL = exe; p.arguments = ["--hold", r.argument, "--parent", "\(getpid())"]
        p.terminationHandler = { [weak self] proc in DispatchQueue.main.async { self?.holderExited(proc) } }
        do { try p.run(); holder = p; holderStarted = Date(); runningResolution = r } catch { Log.write("启动失败: \(error)") }
        updateIcon()
    }

    func stop() {
        guard let h = holder else { return }
        holder = nil; runningResolution = nil
        if h.isRunning {
            h.terminate()
            let end = Date().addingTimeInterval(4)
            while h.isRunning, Date() < end { Thread.sleep(forTimeInterval: 0.05) }
            if h.isRunning { Log.write("虚拟屏进程未按时退出，强制结束"); kill(h.processIdentifier, SIGKILL); h.waitUntilExit() }
        }
        DisplayGuard.restorePending(); updateIcon()
    }

    private func holderExited(_ proc: Process) {
        guard holder === proc else { return }
        holder = nil; runningResolution = nil; DisplayGuard.restorePending(); updateIcon()
        guard proc.terminationStatus != 0 else { return }
        Log.write("虚拟屏进程异常退出 status=\(proc.terminationStatus)"); failedThisSession = true
        if Date().timeIntervalSince(holderStarted) < 5 { showAlert("虚拟屏创建失败", "详见日志 ~/Library/Logs/uu-vdisplay.log") }
    }

    @objc func toggleFromUser() {
        if isOn { if autoUU, sawSession || detector.sessionActive() == true { suppressed = true }; stop(); return }
        guard resolution != nil else { showPanel(page: .add); return }
        suppressed = false; failedThisSession = false; start()
        if autoUU, detector.sessionActive() == true { sawSession = true }
    }

    private func updateAutoTimer() {
        autoTimer?.invalidate(); autoTimer = nil; activeTicks = 0; idleTicks = 0; sawSession = false; suppressed = false; failedThisSession = false
        guard autoUU else { return }
        let t = Timer(timeInterval: 2.5, repeats: true) { [weak self] _ in self?.autoTick() }
        t.tolerance = 0.5; RunLoop.main.add(t, forMode: .common); autoTimer = t
    }

    private func autoTick() {
        guard let active = detector.sessionActive() else { return }
        if active {
            idleTicks = 0; activeTicks += 1; sawSession = true
            if activeTicks == 1 { Log.write("检测到 UU 远程连接") }
            if !isOn, !suppressed, !failedThisSession, resolution != nil, activeTicks >= 2 { start() }
        } else {
            activeTicks = 0; idleTicks += 1; guard idleTicks == 2 else { return }
            suppressed = false; failedThisSession = false
            if sawSession { Log.write("UU 远程已断开"); sawSession = false; stop() }
        }
    }

    @objc private func statusItemClicked() {
        let e = NSApp.currentEvent
        if e?.type == .rightMouseUp || e?.modifierFlags.contains(.control) == true { showContextMenu() }
        else if popover?.isShown == true { popover?.performClose(nil) }
        else if Date().timeIntervalSince(popoverClosedAt) > 0.3 { showPanel(page: .main) }
    }

    func showPanel(page: PanelState.Page) {
        guard let button = statusItem?.button else { return }
        if popover == nil {
            let host = NSHostingController(rootView: PanelView(controller: self, store: store, state: panelState))
            host.sizingOptions = [.preferredContentSize]
            let p = NSPopover(); p.behavior = .transient; p.animates = true; p.contentViewController = host; p.delegate = self
            popover = p
        }
        panelState.reset(page: page); NSApp.activate(ignoringOtherApps: true)
        if popover?.isShown != true { popover?.show(relativeTo: button.bounds, of: button, preferredEdge: .minY) }
        popover?.contentViewController?.view.window?.makeKey()
    }

    func popoverDidClose(_ notification: Notification) { popoverClosedAt = Date(); popover = nil }

    private func showContextMenu() {
        popover?.performClose(nil)
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector, key: String = "") {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key); i.target = self; menu.addItem(i)
        }
        add(isOn ? "关闭虚拟屏" : "开启虚拟屏", #selector(toggleFromUser)); menu.addItem(.separator())
        add("打开日志", #selector(openLog)); add("关于 UU 虚拟屏", #selector(showAbout)); menu.addItem(.separator())
        add("退出", #selector(quit), key: "q")
        statusItem.menu = menu; statusItem.button?.performClick(nil); statusItem.menu = nil
    }

    private func deviceChanged() {
        if isOn {
            if let r = resolution { if r != runningResolution { Log.write("切换设备 \(displayName) \(r.label)"); stop(); start() } }
            else { stop() }
        }
        updateIcon()
    }

    func setAutoUU(_ on: Bool) { autoUU = on; updateAutoTimer(); objectWillChange.send() }
    func setLaunchAtLogin(_ on: Bool) {
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
        catch { showAlert("无法更改登录项", error.localizedDescription) }
        objectWillChange.send()
    }

    @objc func openLog() { popover?.performClose(nil); if !FileManager.default.fileExists(atPath: Log.url.path) { Log.write("日志文件已创建") }; NSWorkspace.shared.open(Log.url) }
    @objc func showAbout() { popover?.performClose(nil); NSApp.activate(ignoringOtherApps: true); NSApp.orderFrontStandardAboutPanel(nil) }
    @objc func quit() { NSApp.terminate(nil) }

    private func updateIcon() {
        objectWillChange.send()
        guard let b = statusItem?.button else { return }
        if let img = NSImage(systemSymbolName: isOn ? "display.2" : "display", accessibilityDescription: "虚拟屏") {
            img.isTemplate = true; b.image = img; b.title = ""
        } else { b.image = nil; b.title = isOn ? "VD●" : "VD" }
        b.toolTip = isOn ? "虚拟屏已开启：\(displayName)" : "UU 虚拟屏"
    }

    private func showAlert(_ title: String, _ text: String) {
        popover?.performClose(nil); NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert(); a.messageText = title; a.informativeText = text; a.runModal()
    }

    private func registerHotKey() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in DispatchQueue.main.async { sharedController?.toggleFromUser() }; return noErr }, 1, &spec, nil, &hotKeyHandler)
        let s = RegisterEventHotKey(UInt32(kVK_ANSI_V), UInt32(cmdKey | optionKey | controlKey), EventHotKeyID(signature: OSType(0x5556_4450), id: 1), GetApplicationEventTarget(), 0, &hotKeyRef)
        if s != noErr { Log.write("快捷键注册失败 \(s)") }
    }
}
