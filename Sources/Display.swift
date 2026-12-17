import CoreGraphics
import Foundation

/// 虚拟屏像素分辨率；HiDPI 下逻辑尺寸为像素的一半。
struct Resolution: Equatable {
    var width: Int
    var height: Int

    var label: String { "\(width)×\(height)" }
    var argument: String { "\(width)x\(height)" }

    static func parse(_ text: String) -> Resolution? {
        let parts = text.lowercased()
            .replacingOccurrences(of: "×", with: "x")
            .replacingOccurrences(of: "*", with: "x")
            .split(separator: "x")
            .map { Int($0.trimmingCharacters(in: .whitespaces)) }
        guard parts.count == 2, let w = parts[0], let h = parts[1],
              (640...7680).contains(w), (480...7680).contains(h),
              w % 2 == 0, h % 2 == 0 else { return nil }
        return Resolution(width: w, height: h)
    }
}

enum Log {
    static let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/uu-vdisplay.log")

    static func write(_ message: String) {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let line = "\(f.string(from: Date())) \(message)\n"
        guard let data = line.data(using: .utf8) else { return }
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile()
            h.write(data)
            try? h.close()
        } else {
            try? data.write(to: url)
        }
    }
}

func onlineDisplays() -> [CGDirectDisplayID] {
    var count: UInt32 = 0
    CGGetOnlineDisplayList(0, nil, &count)
    var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
    CGGetOnlineDisplayList(count, &ids, &count)
    return Array(ids.prefix(Int(count)))
}

func describeDisplays() -> String {
    onlineDisplays().map { id in
        let m = CGDisplayCopyDisplayMode(id)
        return "id=\(id) main=\(CGDisplayIsMain(id) != 0) mirrorOf=\(CGDisplayMirrorsDisplay(id)) " +
            "points=\(m?.width ?? 0)x\(m?.height ?? 0) pixels=\(m?.pixelWidth ?? 0)x\(m?.pixelHeight ?? 0) " +
            "rot=\(Int(CGDisplayRotation(id)))"
    }.joined(separator: "\n")
}

/// 临时停用显示器（私有接口 CGSConfigureDisplayEnabled，运行时查找，缺失时不可用）。
/// 停用前把显示器写入记录文件，确认恢复后删除；持屏子进程异常退出时，主程序据此兜底恢复。
enum DisplayGuard {
    private typealias EnableFn = @convention(c) (CGDisplayConfigRef?, CGDirectDisplayID, Bool) -> CGError
    private static let enableFn: EnableFn? = {
        guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGSConfigureDisplayEnabled") else { return nil }
        return unsafeBitCast(sym, to: EnableFn.self)
    }()

    static var available: Bool { enableFn != nil }

    static let url: URL = {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Caches/io.github.itsmaige.uu-vdisplay")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("disabled-displays")
    }()

    /// 在一次配置事务中启用或停用显示器；任一显示器配置失败则不提交
    static func set(_ ids: [CGDirectDisplayID], enabled: Bool) -> Bool {
        guard let fn = enableFn, !ids.isEmpty else { return false }
        var cfg: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&cfg) == .success, let cfg else { return false }
        for id in ids where fn(cfg, id, enabled) != .success {
            CGCancelDisplayConfiguration(cfg)
            return false
        }
        return CGCompleteDisplayConfiguration(cfg, .forSession) == .success
    }

    static func record(_ ids: [CGDirectDisplayID]) {
        try? ids.map(String.init).joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
    }

    static func pending() -> [CGDirectDisplayID] {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").compactMap { CGDirectDisplayID($0) }
    }

    static func clear() {
        try? FileManager.default.removeItem(at: url)
    }

    /// 恢复记录中的显示器，确认重新上线后删除记录；阻塞，最多约 attempts 秒
    @discardableResult
    static func restorePending(attempts: Int = 5) -> Bool {
        let ids = pending()
        guard !ids.isEmpty else { return true }
        for attempt in 1...attempts {
            if ids.allSatisfy(onlineDisplays().contains) || set(ids, enabled: true) {
                for _ in 0..<10 where !ids.allSatisfy(onlineDisplays().contains) { Thread.sleep(forTimeInterval: 0.1) }
                if ids.allSatisfy(onlineDisplays().contains) {
                    clear()
                    Log.write("已恢复显示器 \(ids)（第 \(attempt) 次）")
                    return true
                }
            }
            Thread.sleep(forTimeInterval: 0.3)
        }
        Log.write("恢复显示器 \(ids) 失败，记录保留在 \(url.path)")
        return false
    }
}

/// 创建虚拟屏并让其他显示器镜像它。对象释放或 down() 后虚拟屏消失。
final class VirtualScreen {
    let resolution: Resolution
    private var display: CGVirtualDisplay?
    /// 已尝试过“踢一下”：镜像建好后短暂停用其他显示器，让正在抓旧屏的远控软件改抓虚拟屏
    private var kicked = false
    /// 被临时停用、尚未确认恢复的显示器；非空时不做镜像配置
    private var disabled: [CGDirectDisplayID] = []
    private var nextRestore = Date.distantFuture

    init(resolution: Resolution) {
        self.resolution = resolution
    }

    func up() -> Bool {
        guard display == nil else { return true }
        let r = resolution
        let d = CGVirtualDisplayDescriptor()
        d.queue = DispatchQueue(label: "uu-vdisplay.display")
        d.name = "Virtual Display"
        d.maxPixelsWide = UInt32(r.width)
        d.maxPixelsHigh = UInt32(r.height)
        // 按约 340 ppi 给出物理尺寸，系统据此判断 HiDPI
        d.sizeInMillimeters = CGSize(width: Double(r.width) / 13.5, height: Double(r.height) / 13.5)
        d.vendorID = 0x4D41
        d.productID = 0x5055
        d.serialNum = 1
        guard let v = CGVirtualDisplay(descriptor: d) else {
            Log.write("创建虚拟屏失败")
            return false
        }
        let s = CGVirtualDisplaySettings()
        s.hiDPI = 1
        s.modes = [CGVirtualDisplayMode(width: UInt(r.width / 2), height: UInt(r.height / 2), refreshRate: 60)]
        guard v.apply(s) else {
            Log.write("应用虚拟屏设置失败")
            return false
        }
        display = v
        Log.write("虚拟屏已创建 \(r.label) id=\(v.displayID)")
        settle()
        return true
    }

    /// 补齐 HiDPI 模式与镜像、推进停用显示器的恢复；新屏上线有延迟，需反复调用。
    func settle() {
        if !disabled.isEmpty {
            pollRestore()
            return
        }
        guard let id = display?.displayID, onlineDisplays().contains(id) else { return }
        let r = resolution
        let opts = [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
        let hi = (CGDisplayCopyAllDisplayModes(id, opts) as? [CGDisplayMode])?
            .first { $0.pixelWidth == r.width && $0.pixelHeight == r.height && $0.width == r.width / 2 }
        let cur = CGDisplayCopyDisplayMode(id)
        let modeOK = hi == nil || (cur?.pixelWidth == r.width && cur?.pixelHeight == r.height && cur?.width == r.width / 2)
        let targets = onlineDisplays().filter { $0 != id && CGDisplayMirrorsDisplay($0) != id }
        guard !modeOK || !targets.isEmpty else {
            if !kicked { kick(except: id) }
            return
        }
        var cfg: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&cfg) == .success else { return }
        if !modeOK, let hi { CGConfigureDisplayWithDisplayMode(cfg, id, hi, nil) }
        for p in targets { CGConfigureDisplayMirrorOfDisplay(cfg, p, id) }
        let result = CGCompleteDisplayConfiguration(cfg, .forSession)
        Log.write("配置虚拟屏 mode=\(!modeOK) mirror=\(targets) result=\(result.rawValue)")
    }

    /// 远控软件（如 UU）在会话开始时选定主屏抓取，镜像不会让它换屏；只有被抓的屏消失才会重选。
    /// 故停用其他显示器约 1 秒，再恢复为镜像。
    private func kick(except id: CGDirectDisplayID) {
        kicked = true
        guard DisplayGuard.available else {
            Log.write("系统缺少停用显示器接口，跳过切换抓屏")
            return
        }
        let others = onlineDisplays().filter { $0 != id }
        guard !others.isEmpty else { return }
        DisplayGuard.record(others)
        guard DisplayGuard.set(others, enabled: false) else {
            Log.write("暂停其他显示器失败")
            DisplayGuard.restorePending()
            return
        }
        disabled = others
        nextRestore = Date().addingTimeInterval(1.0)
        Log.write("暂停其他显示器 \(others)，1 秒后恢复")
    }

    /// 到时间后恢复停用的显示器；确认全部重新上线才算完成，否则每秒重试
    private func pollRestore() {
        if disabled.allSatisfy(onlineDisplays().contains) {
            Log.write("恢复其他显示器 \(disabled) 完成")
            disabled = []
            DisplayGuard.clear()
            return
        }
        guard Date() >= nextRestore else { return }
        nextRestore = Date().addingTimeInterval(1.0)
        if !DisplayGuard.set(disabled, enabled: true) {
            Log.write("恢复其他显示器 \(disabled) 失败，1 秒后重试")
        }
    }

    func down() {
        if !disabled.isEmpty {
            DisplayGuard.restorePending()
            disabled = []
        }
        guard let id = display?.displayID else { return }
        var cfg: CGDisplayConfigRef?
        if CGBeginDisplayConfiguration(&cfg) == .success {
            for p in onlineDisplays() where p != id { CGConfigureDisplayMirrorOfDisplay(cfg, p, kCGNullDirectDisplay) }
            CGCompleteDisplayConfiguration(cfg, .forSession)
        }
        display = nil
        Log.write("虚拟屏已移除")
    }
}
