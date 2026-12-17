import Foundation

/// 用户添加的设备：引用预设（id 为预设 id，随版本更新），或自定义（id 以 custom- 开头）。
struct MyDevice: Codable, Identifiable, Equatable {
    var id: String
    var name: String?
    /// 自定义设备的屏幕像素；虚拟屏按 HiDPI 取同样像素，界面为一半
    var width: Int?
    var height: Int?

    var preset: DevicePreset? { Devices.find(id) }
    var displayName: String { preset?.name ?? name ?? "自定义" }
    var screenLabel: String { preset?.screen.label ?? resolution?.label ?? "" }

    /// 虚拟屏像素
    var resolution: Resolution? {
        if let p = preset { return p.resolution }
        guard let w = width, let h = height else { return nil }
        // 与手动输入同样的范围校验，防止设置被改坏后建屏失败
        return Resolution.parse("\(w)x\(h)")
    }
}

final class DeviceStore: ObservableObject {
    @Published private(set) var devices: [MyDevice] = []
    @Published private(set) var selectedID: String?
    /// 设备列表或选中项变化后调用
    var onChange: (() -> Void)?

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: "myDevices") {
            if let list = try? JSONDecoder().decode([MyDevice].self, from: data) {
                devices = list.filter { $0.resolution != nil }
                selectedID = defaults.string(forKey: "selectedDevice")
            } else {
                Log.write("设备列表无法读取，已忽略")
            }
        } else {
            migrateLegacy()
        }
    }

    var selected: MyDevice? {
        devices.first { $0.id == selectedID } ?? devices.first
    }

    func select(_ id: String) {
        guard devices.contains(where: { $0.id == id }), id != selected?.id else { return }
        selectedID = id
        save()
    }

    func add(preset: DevicePreset) {
        guard !devices.contains(where: { $0.id == preset.id }) else { return }
        devices.append(MyDevice(id: preset.id))
        if devices.count == 1 { selectedID = preset.id }
        save()
    }

    @discardableResult
    func addCustom(name: String, resolution r: Resolution) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let d = MyDevice(id: "custom-" + UUID().uuidString, name: trimmed.isEmpty ? "自定义 \(r.label)" : trimmed,
                         width: r.width, height: r.height)
        devices.append(d)
        if devices.count == 1 { selectedID = d.id }
        save()
        return d.id
    }

    func remove(_ id: String) {
        devices.removeAll { $0.id == id }
        if selectedID == id { selectedID = devices.first?.id }
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(devices) { defaults.set(data, forKey: "myDevices") }
        defaults.set(selectedID, forKey: "selectedDevice")
        onChange?()
    }

    /// 0.2.x 只存了 device（预设 id 或 custom）与 resolution：转成一台设备。
    /// 两者都没有但用过旧版（有 autoUU）时，旧版默认的是 OPPO Pad Mini。
    private func migrateLegacy() {
        let legacyID = defaults.string(forKey: "device")
        let legacyRes = defaults.string(forKey: "resolution").flatMap(Resolution.parse)
        if let p = Devices.find(legacyID) {
            devices = [MyDevice(id: p.id)]
        } else if let r = legacyRes {
            let matches = Devices.all.filter { $0.resolution == r }
            if legacyID != "custom", matches.count == 1 {
                devices = [MyDevice(id: matches[0].id)]
            } else {
                // 无匹配或对应多个预设时，保留为自定义，避免猜错设备名
                devices = [MyDevice(id: "custom-" + UUID().uuidString, name: "自定义 \(r.label)", width: r.width, height: r.height)]
            }
        } else if defaults.object(forKey: "autoUU") != nil {
            devices = [MyDevice(id: Devices.standard.id)]
        }
        selectedID = devices.first?.id
        if !devices.isEmpty {
            if let data = try? JSONEncoder().encode(devices) { defaults.set(data, forKey: "myDevices") }
            defaults.set(selectedID, forKey: "selectedDevice")
        }
        defaults.removeObject(forKey: "device")
        defaults.removeObject(forKey: "resolution")
    }
}
