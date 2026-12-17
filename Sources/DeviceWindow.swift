import SwiftUI

/// 窗口内输入状态（不用 @State：仅装命令行工具时 SwiftUI 宏插件不可用）
final class DeviceFormState: ObservableObject {
    @Published var query = ""
    @Published var customName = ""
    @Published var customResolution = ""
    @Published var error = ""
}

struct DeviceManagerView: View {
    @ObservedObject var store: DeviceStore
    @ObservedObject var form: DeviceFormState

    private var results: [DevicePreset] {
        let added = Set(store.devices.map(\.id))
        let q = form.query.trimmingCharacters(in: .whitespaces).lowercased()
        return Devices.all.filter { p in
            !q.isEmpty && !added.contains(p.id) && (p.name.lowercased().contains(q) || p.screen.label.contains(q))
        }
    }

    var body: some View {
        Form {
            Section("我的设备") {
                if store.devices.isEmpty {
                    Text("还没有设备，从下方搜索添加").foregroundStyle(.secondary)
                }
                ForEach(store.devices) { d in
                    HStack {
                        Text(d.displayName)
                        Text(d.screenLabel).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        if d.id == store.selected?.id {
                            Text("当前").font(.caption).foregroundStyle(.secondary)
                        } else {
                            Button("使用") { store.select(d.id) }.buttonStyle(.borderless)
                        }
                        Button { store.remove(d.id) } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                        .help("删除")
                    }
                }
            }

            Section("添加预设设备") {
                TextField("搜索", text: $form.query, prompt: Text("设备名称"))
                ForEach(results, id: \.id) { p in
                    HStack {
                        Text(p.name)
                        Text(p.screen.label).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("添加") { store.add(preset: p) }.buttonStyle(.borderless)
                    }
                }
                if results.isEmpty {
                    Text(form.query.isEmpty ? "输入名称搜索，例如 iPad、MacBook、OPPO" : "没有找到，可在下方手动添加")
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                TextField("名称", text: $form.customName, prompt: Text("例如：我的平板"))
                TextField("分辨率", text: $form.customResolution, prompt: Text("屏幕像素，例如 2520x1680"))
                HStack {
                    Text(form.error).font(.caption).foregroundStyle(.red)
                    Spacer()
                    Button("添加", action: addCustom)
                }
            } header: {
                Text("手动添加")
            } footer: {
                Text("按 HiDPI 创建，界面尺寸为像素的一半。宽高须为偶数。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 600)
    }

    private func addCustom() {
        guard let r = Resolution.parse(form.customResolution) else {
            form.error = "格式为 宽x高，宽 640–7680、高 480–7680，均为偶数"
            return
        }
        store.addCustom(name: form.customName, resolution: r)
        form.customName = ""
        form.customResolution = ""
        form.error = ""
    }
}
