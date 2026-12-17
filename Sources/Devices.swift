enum DeviceCategory {
    case tablet, phone, computer
    var symbolName: String { self == .tablet ? "ipad.landscape" : self == .phone ? "iphone" : "laptopcomputer" }
}

/// 预设设备：screen 为远控全屏可用像素，points 为 HiDPI 逻辑尺寸（默认 screen 一半）。
struct DevicePreset {
    let id, name: String
    let category: DeviceCategory
    let screen: Resolution
    let pointsWide, pointsHigh: Int
    var resolution: Resolution { Resolution(width: pointsWide * 2, height: pointsHigh * 2) }
}

enum Devices {
    static let groups: [(title: String, devices: [DevicePreset])] = [
        ("平板", [
            d("oppo-pad-mini", "OPPO Pad Mini", .tablet, 2520, 1680),
            d("ipad-mini-2026", "iPad mini（2026）", .tablet, 2316, 1512),
            d("ipad-mini-a17", "iPad mini（A17 Pro）", .tablet, 2266, 1488),
            d("ipad-11", "iPad / iPad Air 11 英寸", .tablet, 2360, 1640),
            d("ipad-air-13", "iPad Air 13 英寸", .tablet, 2732, 2048),
            d("ipad-pro-11", "iPad Pro 11 英寸（M4 及以后）", .tablet, 2420, 1668),
            d("ipad-pro-13", "iPad Pro 13 英寸（M4 及以后）", .tablet, 2752, 2064),
            d("galaxy-tab-s-11", "Galaxy Tab S9", .tablet, 2560, 1600),
            d("xiaomi-pad-7", "小米平板 7", .tablet, 3200, 2136),
        ]),
        ("手机", [
            d("iphone-duo", "iPhone Duo（展开）", .phone, 2670, 1878),
        ]),
        // 刘海机型取刘海以下全屏区域；MacBook Air 按 macOS 默认缩放
        ("电脑", [
            d("macbook-air-13", "MacBook Air 13 英寸", .computer, 2560, 1600, 1470, 919),
            d("macbook-air-15", "MacBook Air 15 英寸", .computer, 2880, 1800, 1710, 1069),
            d("macbook-pro-14", "MacBook Pro 14 英寸", .computer, 3024, 1890),
            d("macbook-pro-16", "MacBook Pro 16 英寸", .computer, 3456, 2160),
        ]),
    ]

    static let all = groups.flatMap(\.devices)
    static let standard = all[0]
    static func find(_ id: String?) -> DevicePreset? { all.first { $0.id == id } }

    private static func d(_ id: String, _ name: String, _ cat: DeviceCategory, _ w: Int, _ h: Int, _ pw: Int? = nil, _ ph: Int? = nil) -> DevicePreset {
        DevicePreset(id: id, name: name, category: cat, screen: Resolution(width: w, height: h), pointsWide: pw ?? w / 2, pointsHigh: ph ?? h / 2)
    }
}
