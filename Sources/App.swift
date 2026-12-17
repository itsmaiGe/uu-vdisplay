import AppKit
import Carbon.HIToolbox
import ServiceManagement

weak var sharedController: Controller?

final class Controller: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let defaults = UserDefaults.standard
    private var statusItem: NSStatusItem!
    private var holder: Process?
    private var holderStarted = Date.distantPast
    private let detector = UUDetector()
    private var autoTimer: Timer?
    private var idleTicks = 0
    private var sawSession = false
    /// 自动模式下，会话中被手动关闭后，直到本次会话结束都不再自动开启
    private var suppressed = false
    private var hotKeyRef: EventHotKeyRef?
    private var hotKeyHandler: EventHandlerRef?

    // MARK: 设置

    private var storedResolution: Resolution? {
        defaults.string(forKey: "resolution").flatMap(Resolution.parse)
    }

    /// 选了预设设备时用设备分辨率（随版本更新）；自定义时用保存的分辨率。
    var resolution: Resolution {
        get { device?.resolution ?? storedResolution ?? Devices.standard.resolution }
        set { defaults.set(newValue.argument, forKey: "resolution") }
    }

    /// 当前选中的预设设备；自定义分辨率时为 nil。未存过设备时按分辨率匹配。
    var device: DevicePreset? {
        let id = defaults.string(forKey: "device")
        if id == Devices.customID { return nil }
        if let d = Devices.find(id) { return d }
        guard let r = storedResolution else { return Devices.standard }
        return Devices.all.first { $0.resolution == r }
    }

    var displayName: String { device?.name ?? "自定义" }

    /// 界面逻辑尺寸（“看起来像”），HiDPI 下为像素的一半
    var pointsLabel: String { "界面 \(resolution.width / 2)×\(resolution.height / 2)" }

    var autoUU: Bool {
        get { defaults.bool(forKey: "autoUU") }
        set { defaults.set(newValue, forKey: "autoUU") }
    }

    var isOn: Bool { holder?.isRunning == true }

    // MARK: 生命周期

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        registerHotKey()
        updateAutoTimer()
        updateIcon()
        Log.write("程序启动 \(displayName) \(resolution.label) 自动=\(autoUU)")
    }

    func applicationWillTerminate(_ notification: Notification) {
        stop()
    }

    // MARK: 开关

    func start() {
        guard !isOn, let exe = Bundle.main.executableURL else { return }
        let p = Process()
        p.executableURL = exe
        p.arguments = ["--hold", resolution.argument]
        p.terminationHandler = { [weak self] proc in
            DispatchQueue.main.async { self?.holderExited(proc) }
        }
        do {
            try p.run()
            holder = p
            holderStarted = Date()
        } catch {
            Log.write("启动失败: \(error)")
        }
        updateIcon()
    }

    func stop() {
        guard let h = holder else { return }
        holder = nil
        if h.isRunning {
            h.terminate()
            h.waitUntilExit()
        }
        updateIcon()
    }

    private func holderExited(_ proc: Process) {
        guard holder === proc else { return }
        holder = nil
        updateIcon()
        if proc.terminationStatus != 0, Date().timeIntervalSince(holderStarted) < 5 {
            showAlert("虚拟屏创建失败", "详见日志 ~/Library/Logs/uu-vdisplay.log")
        }
    }

    @objc func toggleFromUser() {
        if isOn {
            if autoUU, detector.sessionActive() { suppressed = true }
            stop()
        } else {
            suppressed = false
            start()
            if autoUU, detector.sessionActive() { sawSession = true }
        }
    }

    // MARK: 自动模式

    private func updateAutoTimer() {
        autoTimer?.invalidate()
        autoTimer = nil
        idleTicks = 0
        sawSession = false
        suppressed = false
        guard autoUU else { return }
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.autoTick() }
        RunLoop.main.add(t, forMode: .common)
        autoTimer = t
    }

    private func autoTick() {
        if detector.sessionActive() {
            idleTicks = 0
            if !isOn, !suppressed {
                Log.write("检测到 UU 远程连接")
                start()
            }
            sawSession = true
        } else if sawSession {
            idleTicks += 1
            if idleTicks >= 3 {
                Log.write("UU 远程已断开")
                sawSession = false
                suppressed = false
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

        let deviceItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        deviceItem.attributedTitle = Self.title("设备", displayName)
        let sub = NSMenu()
        let current = device
        for (i, group) in Devices.groups.enumerated() {
            if i > 0 { sub.addItem(.separator()) }
            sub.addItem(Self.header(group.title))
            for d in group.devices {
                let item = NSMenuItem(title: d.name, action: #selector(pickDevice(_:)), keyEquivalent: "")
                item.attributedTitle = Self.title(d.name, d.screen.label)
                item.target = self
                item.representedObject = d.id
                if d.id == current?.id { item.state = .on }
                sub.addItem(item)
            }
        }
        sub.addItem(.separator())
        let custom = NSMenuItem(title: "自定义…", action: #selector(pickCustom), keyEquivalent: "")
        custom.attributedTitle = Self.title("自定义…", current == nil ? resolution.label : "")
        custom.target = self
        if current == nil { custom.state = .on }
        sub.addItem(custom)
        deviceItem.submenu = sub
        menu.addItem(deviceItem)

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

    private static func header(_ text: String) -> NSMenuItem {
        if #available(macOS 14.0, *) { return .sectionHeader(title: text) }
        let item = NSMenuItem(title: text, action: nil, keyEquivalent: "")
        item.attributedTitle = NSAttributedString(string: text, attributes: [
            .font: NSFont.boldSystemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.secondaryLabelColor,
        ])
        item.isEnabled = false
        return item
    }

    @objc private func pickDevice(_ sender: NSMenuItem) {
        guard let d = Devices.find(sender.representedObject as? String) else { return }
        apply(resolution: d.resolution, deviceID: d.id)
    }

    @objc private func pickCustom() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "自定义分辨率"
        alert.informativeText = "输入像素分辨率，例如 2520x1680。宽高须为偶数，HiDPI 下界面按一半尺寸显示。"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 200, height: 24))
        field.stringValue = resolution.argument
        alert.accessoryView = field
        alert.addButton(withTitle: "确定")
        alert.addButton(withTitle: "取消")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        guard let r = Resolution.parse(field.stringValue) else {
            showAlert("分辨率无效", "格式为 宽x高，宽 640–7680、高 480–7680，且均为偶数。")
            return
        }
        apply(resolution: r, deviceID: Devices.customID)
    }

    private func apply(resolution r: Resolution, deviceID: String) {
        guard r != resolution || deviceID != (device?.id ?? Devices.customID) else { return }
        resolution = r
        defaults.set(deviceID, forKey: "device")
        Log.write("切换设备 \(displayName) \(r.label)")
        if isOn {
            stop()
            start()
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
