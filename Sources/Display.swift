import CoreGraphics
import Foundation

struct Resolution: Equatable {
    var width: Int, height: Int
    var label: String { "\(width)×\(height)" }
    var argument: String { "\(width)x\(height)" }

    static func parse(_ text: String) -> Resolution? {
        let p = text.lowercased().replacingOccurrences(of: "×", with: "x").replacingOccurrences(of: "*", with: "x")
            .split(separator: "x").map { Int($0.trimmingCharacters(in: .whitespaces)) }
        guard p.count == 2, let w = p[0], let h = p[1], (640...7680).contains(w), (480...7680).contains(h), w % 2 == 0, h % 2 == 0 else { return nil }
        return Resolution(width: w, height: h)
    }
}

enum Log {
    static let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/uu-vdisplay.log")
    private static let fmt: DateFormatter = { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm:ss"; return f }()
    static func write(_ message: String) {
        guard let data = "\(fmt.string(from: Date())) \(message)\n".data(using: .utf8) else { return }
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(data); try? h.close() } else { try? data.write(to: url) }
    }
}

func onlineDisplays() -> [CGDirectDisplayID] {
    var n: UInt32 = 0; CGGetOnlineDisplayList(0, nil, &n)
    var ids = [CGDirectDisplayID](repeating: 0, count: Int(n)); CGGetOnlineDisplayList(n, &ids, &n)
    return Array(ids.prefix(Int(n)))
}

func withDisplayConfig(_ body: (CGDisplayConfigRef) -> Bool) -> CGError {
    var cfg: CGDisplayConfigRef?
    let r = CGBeginDisplayConfiguration(&cfg)
    guard r == .success, let cfg else { return r }
    guard body(cfg) else { CGCancelDisplayConfiguration(cfg); return .failure }
    return CGCompleteDisplayConfiguration(cfg, .forSession)
}

func describeDisplays() -> String {
    onlineDisplays().map { id in
        let m = CGDisplayCopyDisplayMode(id)
        return "id=\(id) main=\(CGDisplayIsMain(id) != 0) mirrorOf=\(CGDisplayMirrorsDisplay(id)) points=\(m?.width ?? 0)x\(m?.height ?? 0) pixels=\(m?.pixelWidth ?? 0)x\(m?.pixelHeight ?? 0) rot=\(Int(CGDisplayRotation(id)))"
    }.joined(separator: "\n")
}

/// 临时停用显示器（私有接口 CGSConfigureDisplayEnabled，停用前落盘记录，异常退出时兜底恢复）。
enum DisplayGuard {
    private typealias EnableFn = @convention(c) (CGDisplayConfigRef?, CGDirectDisplayID, Bool) -> CGError
    private static let enableFn = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGSConfigureDisplayEnabled").map { unsafeBitCast($0, to: EnableFn.self) }
    static var available: Bool { enableFn != nil }
    static let url: URL = {
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches/io.github.itsmaige.uu-vdisplay")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("disabled-displays")
    }()

    static func set(_ ids: [CGDirectDisplayID], enabled: Bool) -> Bool {
        guard let fn = enableFn, !ids.isEmpty else { return false }
        return withDisplayConfig { cfg in ids.allSatisfy { fn(cfg, $0, enabled) == .success } } == .success
    }
    static func record(_ ids: [CGDirectDisplayID]) { try? ids.map(String.init).joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8) }
    static func pending() -> [CGDirectDisplayID] { ((try? String(contentsOf: url, encoding: .utf8)) ?? "").split(separator: "\n").compactMap { CGDirectDisplayID($0) } }
    static func clear() { try? FileManager.default.removeItem(at: url) }

    @discardableResult
    static func restorePending(attempts: Int = 5) -> Bool {
        let ids = pending(); guard !ids.isEmpty else { return true }
        for attempt in 1...attempts {
            if ids.allSatisfy(onlineDisplays().contains) || set(ids, enabled: true) {
                for _ in 0..<10 where !ids.allSatisfy(onlineDisplays().contains) { Thread.sleep(forTimeInterval: 0.1) }
                if ids.allSatisfy(onlineDisplays().contains) { clear(); Log.write("已恢复显示器 \(ids)（第 \(attempt) 次）"); return true }
            }
            Thread.sleep(forTimeInterval: 0.3)
        }
        Log.write("恢复显示器 \(ids) 失败，记录保留在 \(url.path)"); return false
    }
}

/// 创建虚拟屏并让其他显示器镜像它；对象释放或 down() 后虚拟屏消失。
final class VirtualScreen {
    let resolution: Resolution
    private var display: CGVirtualDisplay?, kicked = false, disabled: [CGDirectDisplayID] = [], nextRestore = Date.distantFuture
    init(resolution: Resolution) { self.resolution = resolution }

    func up() -> Bool {
        guard display == nil else { return true }
        let r = resolution, d = CGVirtualDisplayDescriptor()
        d.queue = DispatchQueue(label: "uu-vdisplay.display"); d.name = "Virtual Display"
        d.maxPixelsWide = UInt32(r.width); d.maxPixelsHigh = UInt32(r.height)
        d.sizeInMillimeters = CGSize(width: Double(r.width) / 13.5, height: Double(r.height) / 13.5)
        d.vendorID = 0x4D41; d.productID = 0x5055; d.serialNum = 1
        guard let v = CGVirtualDisplay(descriptor: d) else { Log.write("创建虚拟屏失败"); return false }
        let s = CGVirtualDisplaySettings(); s.hiDPI = 1
        s.modes = [CGVirtualDisplayMode(width: UInt(r.width / 2), height: UInt(r.height / 2), refreshRate: 60)]
        guard v.apply(s) else { Log.write("应用虚拟屏设置失败"); return false }
        display = v; Log.write("虚拟屏已创建 \(r.label) id=\(v.displayID)")
        _ = settle(); return true
    }

    /// 补齐 HiDPI 模式与镜像、推进停用显示器恢复；返回 true 表示已稳定无需继续轮询。
    func settle() -> Bool {
        if !disabled.isEmpty { pollRestore(); return false }
        guard let id = display?.displayID, onlineDisplays().contains(id) else { return false }
        let r = resolution, cur = CGDisplayCopyDisplayMode(id)
        var modeOK = cur?.pixelWidth == r.width && cur?.pixelHeight == r.height && cur?.width == r.width / 2
        let hi: CGDisplayMode? = modeOK ? nil : (CGDisplayCopyAllDisplayModes(id, [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary) as? [CGDisplayMode])?
            .first { $0.pixelWidth == r.width && $0.pixelHeight == r.height && $0.width == r.width / 2 }
        if hi == nil { modeOK = true }
        let targets = onlineDisplays().filter { $0 != id && CGDisplayMirrorsDisplay($0) != id }
        guard !modeOK || !targets.isEmpty else {
            if !kicked { kick(except: id); return disabled.isEmpty }
            return true
        }
        let result = withDisplayConfig { cfg in
            if !modeOK, let hi { CGConfigureDisplayWithDisplayMode(cfg, id, hi, nil) }
            for p in targets { CGConfigureDisplayMirrorOfDisplay(cfg, p, id) }
            return true
        }
        Log.write("配置虚拟屏 mode=\(!modeOK) mirror=\(targets) result=\(result.rawValue)")
        return false
    }

    private func kick(except id: CGDirectDisplayID) {
        kicked = true
        guard DisplayGuard.available else { Log.write("系统缺少停用显示器接口，跳过切换抓屏"); return }
        let others = onlineDisplays().filter { $0 != id }; guard !others.isEmpty else { return }
        DisplayGuard.record(others)
        guard DisplayGuard.set(others, enabled: false) else { Log.write("暂停其他显示器失败"); DisplayGuard.restorePending(); return }
        disabled = others; nextRestore = Date().addingTimeInterval(1.0)
        Log.write("暂停其他显示器 \(others)，1 秒后恢复")
    }

    private func pollRestore() {
        if disabled.allSatisfy(onlineDisplays().contains) { Log.write("恢复其他显示器 \(disabled) 完成"); disabled = []; DisplayGuard.clear(); return }
        guard Date() >= nextRestore else { return }
        nextRestore = Date().addingTimeInterval(1.0)
        if !DisplayGuard.set(disabled, enabled: true) { Log.write("恢复其他显示器 \(disabled) 失败，1 秒后重试") }
    }

    func down() {
        if !disabled.isEmpty { DisplayGuard.restorePending(); disabled = [] }
        guard let id = display?.displayID else { return }
        _ = withDisplayConfig { cfg in for p in onlineDisplays() where p != id { CGConfigureDisplayMirrorOfDisplay(cfg, p, kCGNullDirectDisplay) }; return true }
        display = nil; Log.write("虚拟屏已移除")
    }
}
