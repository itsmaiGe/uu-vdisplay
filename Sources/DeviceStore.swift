import Foundation

/// 用户添加的设备：预设（id 为预设 id）或自定义（id 以 custom- 开头）。
struct MyDevice: Codable, Identifiable, Equatable {
    var id: String
    var name: String? = nil, width: Int? = nil, height: Int? = nil
    var preset: DevicePreset? { Devices.find(id) }
    var displayName: String { preset?.name ?? name ?? "自定义" }
    var screenLabel: String { preset?.screen.label ?? resolution?.label ?? "" }
    var symbolName: String { preset?.category.symbolName ?? "display" }
    var resolution: Resolution? { preset?.resolution ?? width.flatMap { w in height.flatMap { Resolution.parse("\(w)x\($0)") } } }
}

final class DeviceStore: ObservableObject {
    @Published private(set) var devices: [MyDevice] = []
    @Published private(set) var selectedID: String?
    var onChange: (() -> Void)?
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: "myDevices") {
            if let list = try? JSONDecoder().decode([MyDevice].self, from: data) {
                devices = list.filter { $0.resolution != nil }
                selectedID = defaults.string(forKey: "selectedDevice")
            } else { Log.write("设备列表无法读取，已忽略") }
        } else { migrateLegacy() }
    }

    var selected: MyDevice? { devices.first { $0.id == selectedID } ?? devices.first }
    func select(_ id: String) { guard devices.contains(where: { $0.id == id }), id != selected?.id else { return }; selectedID = id; save() }
    func add(preset: DevicePreset) { guard !devices.contains(where: { $0.id == preset.id }) else { return }; append(MyDevice(id: preset.id)) }
    func remove(_ id: String) { devices.removeAll { $0.id == id }; if selectedID == id { selectedID = devices.first?.id }; save() }

    @discardableResult
    func addCustom(name: String, resolution r: Resolution) -> String {
        let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let d = MyDevice(id: "custom-\(UUID().uuidString)", name: t.isEmpty ? "自定义 \(r.label)" : t, width: r.width, height: r.height)
        append(d); return d.id
    }

    private func append(_ d: MyDevice) { devices.append(d); if devices.count == 1 { selectedID = d.id }; save() }
    private func save() { persist(); onChange?() }
    private func persist() {
        if let data = try? JSONEncoder().encode(devices) { defaults.set(data, forKey: "myDevices") }
        defaults.set(selectedID, forKey: "selectedDevice")
    }

    private func migrateLegacy() {
        let id = defaults.string(forKey: "device"), res = defaults.string(forKey: "resolution").flatMap(Resolution.parse)
        if let p = Devices.find(id) { devices = [MyDevice(id: p.id)] }
        else if let r = res {
            let m = Devices.all.filter { $0.resolution == r }
            devices = id != "custom" && m.count == 1 ? [MyDevice(id: m[0].id)]
                : [MyDevice(id: "custom-\(UUID().uuidString)", name: "自定义 \(r.label)", width: r.width, height: r.height)]
        } else if defaults.object(forKey: "autoUU") != nil { devices = [MyDevice(id: Devices.standard.id)] }
        selectedID = devices.first?.id
        if !devices.isEmpty { persist() }
        defaults.removeObject(forKey: "device"); defaults.removeObject(forKey: "resolution")
    }
}
