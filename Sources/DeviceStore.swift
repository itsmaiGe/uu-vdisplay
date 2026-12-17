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
        return Resolution(width: w, height: h)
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
        if let data = defaults.data(forKey: "myDevices"),
           let list = try? JSONDecoder().decode([MyDevice].self, from: data) {
            devices = list.filter { $0.resolution != nil }
            selectedID = defaults.string(forKey: "selectedDevice")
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

    func addCustom(name: String, resolution r: Resolution) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let d = MyDevice(id: "custom-" + UUID().uuidString, name: trimmed.isEmpty ? "自定义 \(r.label)" : trimmed,
                         width: r.width, height: r.height)
        devices.append(d)
        if devices.count == 1 { selectedID = d.id }
        save()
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

    /// 0.2.x 只存了 device（预设 id 或 custom）与 resolution：转成一台设备
    private func migrateLegacy() {
        let legacyID = defaults.string(forKey: "device")
        let legacyRes = defaults.string(forKey: "resolution").flatMap(Resolution.parse)
        if let p = Devices.find(legacyID) {
            devices = [MyDevice(id: p.id)]
        } else if let r = legacyRes {
            if legacyID != "custom", let p = Devices.all.first(where: { $0.screen == r }) {
                devices = [MyDevice(id: p.id)]
            } else {
                devices = [MyDevice(id: "custom-" + UUID().uuidString, name: "自定义 \(r.label)", width: r.width, height: r.height)]
            }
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
