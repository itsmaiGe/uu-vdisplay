/// 预设设备。
/// screen：设备远控全屏时可用的物理像素（菜单中显示）。
/// points：虚拟屏的逻辑尺寸（界面“看起来像”），默认为 screen 的一半；虚拟屏像素为 points 的 2 倍（HiDPI）。
struct DevicePreset {
    let id: String
    let name: String
    let screen: Resolution
    let pointsWide: Int
    let pointsHigh: Int

    var resolution: Resolution { Resolution(width: pointsWide * 2, height: pointsHigh * 2) }
}

struct DeviceGroup {
    let title: String
    let devices: [DevicePreset]
}

enum Devices {
    static let customID = "custom"

    static let groups: [DeviceGroup] = [
        DeviceGroup(title: "平板", devices: [
            d("oppo-pad-mini", "OPPO Pad Mini", 2520, 1680),
            d("ipad-mini-2026", "iPad mini（2026）", 2316, 1512),
            d("ipad-mini-a17", "iPad mini（A17 Pro）", 2266, 1488),
            d("ipad-11", "iPad / iPad Air 11 英寸", 2360, 1640),
            d("ipad-air-13", "iPad Air 13 英寸", 2732, 2048),
            d("ipad-pro-11", "iPad Pro 11 英寸（M4 及以后）", 2420, 1668),
            d("ipad-pro-13", "iPad Pro 13 英寸（M4 及以后）", 2752, 2064),
            d("galaxy-tab-s-11", "Galaxy Tab S9", 2560, 1600),
            d("xiaomi-pad-7", "小米平板 7", 3200, 2136),
        ]),
        DeviceGroup(title: "手机", devices: [
            d("iphone-duo", "iPhone Duo（展开）", 2670, 1878),
        ]),
        // 刘海机型全屏时只用刘海以下区域；points 取 macOS 默认缩放（“看起来像”）在该区域的尺寸
        DeviceGroup(title: "电脑", devices: [
            d("macbook-air-13", "MacBook Air 13 英寸", 2560, 1600, points: 1470, 919),
            d("macbook-air-15", "MacBook Air 15 英寸", 2880, 1800, points: 1710, 1069),
            d("macbook-pro-14", "MacBook Pro 14 英寸", 3024, 1890),
            d("macbook-pro-16", "MacBook Pro 16 英寸", 3456, 2160),
        ]),
    ]

    static let all: [DevicePreset] = groups.flatMap(\.devices)
    static let standard = all[0]

    static func find(_ id: String?) -> DevicePreset? {
        all.first { $0.id == id }
    }

    private static func d(_ id: String, _ name: String, _ w: Int, _ h: Int) -> DevicePreset {
        DevicePreset(id: id, name: name, screen: Resolution(width: w, height: h), pointsWide: w / 2, pointsHigh: h / 2)
    }

    private static func d(_ id: String, _ name: String, _ w: Int, _ h: Int, points pw: Int, _ ph: Int) -> DevicePreset {
        DevicePreset(id: id, name: name, screen: Resolution(width: w, height: h), pointsWide: pw, pointsHigh: ph)
    }
}
