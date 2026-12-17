import AppKit
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI

weak var sharedController: Controller?

final class Controller: NSObject, NSApplicationDelegate, NSMenuDelegate {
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
    private var managerWindow: NSWindow?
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

    // MARK: 生命周期

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 上次持屏进程异常退出时可能留下被停用的显示器
        DisplayGuard.restorePending()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        store.onChange = { [weak self] in self?.deviceChanged() }
        registerHotKey()
        updateAutoTimer()
        updateIcon()
        Log.write("程序启动 \(displayName) \(resolution?.label ?? "") 自动=\(autoUU)")
        if store.devices.isEmpty { openManager() }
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
            guard resolution != nil else { openManager(); return }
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

    // MARK: 菜单

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let state = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        state.attributedTitle = isOn
            ? Self.title("虚拟屏已开启：\(displayName)", pointsLabel)
            : Self.title("虚拟屏未开启", "")
        state.isEnabled = false
        menu.addItem(state)

        let toggle = NSMenuItem(title: isOn ? "关闭虚拟屏" : "开启虚拟屏", action: #selector(toggleFromUser), keyEquivalent: "v")
        toggle.keyEquivalentModifierMask = [.control, .option, .command]
        toggle.target = self
        menu.addItem(toggle)
        menu.addItem(.separator())

        let current = device?.id
        for d in store.devices {
            let item = NSMenuItem(title: d.displayName, action: #selector(pickDevice(_:)), keyEquivalent: "")
            item.attributedTitle = Self.title(d.displayName, d.screenLabel)
            item.target = self
            item.representedObject = d.id
            if d.id == current { item.state = .on }
            menu.addItem(item)
        }
        let manage = NSMenuItem(title: store.devices.isEmpty ? "添加设备…" : "添加或管理设备…",
                                action: #selector(openManager), keyEquivalent: "")
        manage.target = self
        menu.addItem(manage)
        menu.addItem(.separator())

        let auto = NSMenuItem(title: "检测到 UU 远程时自动开关", action: #selector(toggleAuto), keyEquivalent: "")
        auto.target = self
        auto.state = autoUU ? .on : .off
        menu.addItem(auto)

        let login = NSMenuItem(title: "登录时启动", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())

        let about = NSMenuItem(title: "关于 UU 虚拟屏", action: #selector(showAbout), keyEquivalent: "")
        about.target = self
        menu.addItem(about)

        let log = NSMenuItem(title: "打开日志", action: #selector(openLog), keyEquivalent: "")
        log.target = self
        menu.addItem(log)

        let quit = NSMenuItem(title: "退出", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
    }

    /// 主标题 + 浅色小字说明
    private static func title(_ main: String, _ detail: String) -> NSAttributedString {
        let s = NSMutableAttributedString(string: main, attributes: [.font: NSFont.menuFont(ofSize: 0)])
        if !detail.isEmpty {
            s.append(NSAttributedString(string: "  " + detail, attributes: [
                .font: NSFont.menuFont(ofSize: NSFont.smallSystemFontSize),
                .foregroundColor: NSColor.secondaryLabelColor,
            ]))
        }
        return s
    }

    @objc private func pickDevice(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        store.select(id)
    }

    @objc func openManager() {
        if managerWindow == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: DeviceManagerView(store: store, form: DeviceFormState())))
            w.title = "添加或管理设备"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            managerWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        managerWindow?.makeKeyAndOrderFront(nil)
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

    @objc private func toggleAuto() {
        autoUU.toggle()
        updateAutoTimer()
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            showAlert("无法更改登录项", error.localizedDescription)
        }
    }

    @objc private func openLog() {
        if !FileManager.default.fileExists(atPath: Log.url.path) { Log.write("日志文件已创建") }
        NSWorkspace.shared.open(Log.url)
    }

    @objc private func showAbout() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(nil)
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    private func updateIcon() {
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
        button.toolTip = isOn ? "虚拟屏已开启：\(displayName)，\(pointsLabel)" : "虚拟屏未开启"
    }

    private func showAlert(_ title: String, _ text: String) {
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
