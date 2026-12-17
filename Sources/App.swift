import AppKit
import Carbon.HIToolbox
import Combine
import ServiceManagement
import SwiftUI

weak var sharedController: Controller?

final class Controller: NSObject, NSApplicationDelegate, NSPopoverDelegate, ObservableObject {
    let objectWillChange = ObservableObjectPublisher()
    private let defaults = UserDefaults.standard
    private var statusItem: NSStatusItem!
    private var holder: Process?
    private var holderStarted = Date.distantPast
    private let detector = UUDetector()
    private var autoTimer: Timer?
    private var idleTicks = 0
    /// 会话连续存在的秒数；连上约 2 秒后再建屏，确保 UU 已开始抓屏，随后由 VirtualScreen.kick 让它改抓虚拟屏
    private var activeTicks = 0
    private let connectDelay = 2
    private var sawSession = false
    /// 自动模式下，会话中被手动关闭后，直到本次会话结束都不再自动开启
    private var suppressed = false
    /// 虚拟屏异常退出后，本次会话内不再自动重试，避免反复失败
    private var failedThisSession = false
    private var hotKeyRef: EventHotKeyRef?
    private var hotKeyHandler: EventHandlerRef?
    private let store = DeviceStore()
    private var popover: NSPopover?
    /// 面板展开时点图标：鼠标按下已让面板关闭，松开时不应再打开
    private var popoverClosedAt = Date.distantPast
    private let panelState = PanelState()
    /// 正在运行的虚拟屏分辨率
    private var runningResolution: Resolution?

    // MARK: 设置

    var device: MyDevice? { store.selected }
    var resolution: Resolution? { device?.resolution }
    var displayName: String { device?.displayName ?? "未选择设备" }

    /// 界面逻辑尺寸（“看起来像”），HiDPI 下为像素的一半
    var pointsLabel: String {
        guard let r = runningResolution ?? resolution else { return "" }
        return "界面 \(r.width / 2)×\(r.height / 2)"
    }

    var autoUU: Bool {
        get { defaults.bool(forKey: "autoUU") }
        set { defaults.set(newValue, forKey: "autoUU") }
    }

    var isOn: Bool { holder?.isRunning == true }

    var hasDevices: Bool { !store.devices.isEmpty }

    var statusText: String {
        if isOn { return "已开启 · \(pointsLabel)" }
        return hasDevices ? "未开启" : "请先添加设备"
    }

    var launchAtLogin: Bool { SMAppService.mainApp.status == .enabled }

    // MARK: 生命周期

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 上次持屏进程异常退出时可能留下被停用的显示器
        DisplayGuard.restorePending()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(statusItemClicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        store.onChange = { [weak self] in self?.deviceChanged() }
        registerHotKey()
        updateAutoTimer()
        updateIcon()
        Log.write("程序启动 \(displayName) \(resolution?.label ?? "") 自动=\(autoUU)")
        if store.devices.isEmpty {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.showPanel(page: .add) }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        stop()
    }

    // MARK: 开关

    func start() {
        guard !isOn, let exe = Bundle.main.executableURL else { return }
        guard let r = resolution else {
            Log.write("未添加设备，无法开启")
            return
        }
        let p = Process()
        p.executableURL = exe
        p.arguments = ["--hold", r.argument, "--parent", "\(getpid())"]
        p.terminationHandler = { [weak self] proc in
            DispatchQueue.main.async { self?.holderExited(proc) }
        }
        do {
            try p.run()
            holder = p
            holderStarted = Date()
            runningResolution = r
        } catch {
            Log.write("启动失败: \(error)")
        }
        updateIcon()
    }

    func stop() {
        guard let h = holder else { return }
        holder = nil
        runningResolution = nil
        if h.isRunning {
            h.terminate()
            // 最多等约 4 秒，仍未退出则强制结束
            let deadline = Date().addingTimeInterval(4)
            while h.isRunning, Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
            if h.isRunning {
                Log.write("虚拟屏进程未按时退出，强制结束")
                kill(h.processIdentifier, SIGKILL)
                h.waitUntilExit()
            }
        }
        DisplayGuard.restorePending()
        updateIcon()
    }

    private func holderExited(_ proc: Process) {
        guard holder === proc else { return }
        holder = nil
        runningResolution = nil
        DisplayGuard.restorePending()
        updateIcon()
        guard proc.terminationStatus != 0 else { return }
        Log.write("虚拟屏进程异常退出 status=\(proc.terminationStatus)")
        failedThisSession = true
        if Date().timeIntervalSince(holderStarted) < 5 {
            showAlert("虚拟屏创建失败", "详见日志 ~/Library/Logs/uu-vdisplay.log")
        }
    }

    @objc func toggleFromUser() {
        if isOn {
            if autoUU, sawSession || detector.sessionActive() == true { suppressed = true }
            stop()
        } else {
            guard resolution != nil else { showPanel(page: .add); return }
            suppressed = false
            failedThisSession = false
            start()
            if autoUU, detector.sessionActive() == true { sawSession = true }
        }
    }

    // MARK: 自动模式

    private func updateAutoTimer() {
        autoTimer?.invalidate()
        autoTimer = nil
        idleTicks = 0
        activeTicks = 0
        sawSession = false
        suppressed = false
        failedThisSession = false
        guard autoUU else { return }
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.autoTick() }
        RunLoop.main.add(t, forMode: .common)
        autoTimer = t
    }

    private func autoTick() {
        // 检测失败时保持原状态
        guard let active = detector.sessionActive() else { return }
        if active {
            idleTicks = 0
            activeTicks += 1
            if activeTicks == 1 { Log.write("检测到 UU 远程连接") }
            if !isOn, !suppressed, !failedThisSession, resolution != nil, activeTicks >= connectDelay {
                start()
            }
            sawSession = true
        } else {
            activeTicks = 0
            idleTicks += 1
            // 连续约 3 秒无会话视为会话结束
            guard idleTicks == 3 else { return }
            suppressed = false
            failedThisSession = false
            if sawSession {
                Log.write("UU 远程已断开")
                sawSession = false
                stop()
            }
        }
    }

    // MARK: 菜单栏图标：左键打开面板，右键显示基础操作

    @objc private func statusItemClicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            showContextMenu()
        } else if popover?.isShown == true {
            popover?.performClose(nil)
        } else if Date().timeIntervalSince(popoverClosedAt) > 0.3 {
            showPanel(page: .main)
        }
    }

    func showPanel(page: PanelState.Page) {
        guard let button = statusItem?.button else { return }
        if popover == nil {
            let host = NSHostingController(rootView: PanelView(controller: self, store: store, state: panelState))
            host.sizingOptions = [.preferredContentSize]
            let p = NSPopover()
            p.behavior = .transient
            p.animates = true
            p.contentViewController = host
            p.delegate = self
            popover = p
        }
        panelState.reset(page: page)
        NSApp.activate(ignoringOtherApps: true)
        if popover?.isShown != true {
            popover?.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
        popover?.contentViewController?.view.window?.makeKey()
    }

    func closePanel() {
        popover?.performClose(nil)
    }

    func popoverDidClose(_ notification: Notification) {
        popoverClosedAt = Date()
    }

    private func showContextMenu() {
        closePanel()
        let menu = NSMenu()
        let toggle = NSMenuItem(title: isOn ? "关闭虚拟屏" : "开启虚拟屏", action: #selector(toggleFromUser), keyEquivalent: "")
        toggle.target = self
        menu.addItem(toggle)
        menu.addItem(.separator())
        for (title, action) in [("打开日志", #selector(openLog)), ("关于 UU 虚拟屏", #selector(showAbout))] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "退出", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    /// 选中设备变化：开启中则按新分辨率重建；设备全删则关闭
    private func deviceChanged() {
        if isOn {
            if let r = resolution {
                if r != runningResolution {
                    Log.write("切换设备 \(displayName) \(r.label)")
                    stop()
                    start()
                }
            } else {
                stop()
            }
        }
        updateIcon()
    }

    func setAutoUU(_ on: Bool) {
        autoUU = on
        updateAutoTimer()
        objectWillChange.send()
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            showAlert("无法更改登录项", error.localizedDescription)
        }
        objectWillChange.send()
    }

    @objc func openLog() {
        closePanel()
        if !FileManager.default.fileExists(atPath: Log.url.path) { Log.write("日志文件已创建") }
        NSWorkspace.shared.open(Log.url)
    }

    @objc func showAbout() {
        closePanel()
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(nil)
    }

    @objc func quit() {
        NSApp.terminate(nil)
    }

    private func updateIcon() {
        objectWillChange.send()
        guard let button = statusItem?.button else { return }
        let name = isOn ? "display.2" : "display"
        if let image = NSImage(systemSymbolName: name, accessibilityDescription: "虚拟屏") {
            image.isTemplate = true
            button.image = image
            button.title = ""
        } else {
            button.image = nil
            button.title = isOn ? "VD●" : "VD"
        }
        button.toolTip = isOn ? "虚拟屏已开启：\(displayName)" : "UU 虚拟屏"
    }

    private func showAlert(_ title: String, _ text: String) {
        closePanel()
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.runModal()
    }

    // MARK: 全局快捷键 ⌃⌥⌘V（Carbon 热键，无需辅助功能权限）

    private func registerHotKey() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { sharedController?.toggleFromUser() }
            return noErr
        }, 1, &spec, nil, &hotKeyHandler)
        let id = EventHotKeyID(signature: OSType(0x5556_4450), id: 1)
        let status = RegisterEventHotKey(UInt32(kVK_ANSI_V), UInt32(cmdKey | optionKey | controlKey), id,
                                         GetApplicationEventTarget(), 0, &hotKeyRef)
        if status != noErr { Log.write("快捷键注册失败 \(status)") }
    }
}
