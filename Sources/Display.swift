import CoreGraphics
import Foundation

/// 虚拟屏像素分辨率；HiDPI 下逻辑尺寸为像素的一半。
struct Resolution: Equatable {
    var width: Int
    var height: Int

    var label: String { "\(width)×\(height)" }
    var argument: String { "\(width)x\(height)" }

    static let standard = Resolution(width: 2520, height: 1680)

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

/// 创建虚拟屏并让其他显示器镜像它。对象释放或 down() 后虚拟屏消失。
final class VirtualScreen {
    let resolution: Resolution
    private var display: CGVirtualDisplay?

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

    /// 补齐 HiDPI 模式与镜像；新屏上线有延迟，需反复调用直到无事可做。
    func settle() {
        guard let id = display?.displayID, onlineDisplays().contains(id) else { return }
        let r = resolution
        let opts = [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
        let hi = (CGDisplayCopyAllDisplayModes(id, opts) as? [CGDisplayMode])?
            .first { $0.pixelWidth == r.width && $0.width == r.width / 2 }
        let cur = CGDisplayCopyDisplayMode(id)
        let modeOK = hi == nil || (cur?.pixelWidth == r.width && cur?.width == r.width / 2)
        let targets = onlineDisplays().filter { $0 != id && CGDisplayMirrorsDisplay($0) != id }
        guard !modeOK || !targets.isEmpty else { return }
        var cfg: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&cfg) == .success else { return }
        if !modeOK, let hi { CGConfigureDisplayWithDisplayMode(cfg, id, hi, nil) }
        for p in targets { CGConfigureDisplayMirrorOfDisplay(cfg, p, id) }
        let result = CGCompleteDisplayConfiguration(cfg, .forSession)
        Log.write("配置虚拟屏 mode=\(!modeOK) mirror=\(targets) result=\(result.rawValue)")
    }

    func down() {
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
