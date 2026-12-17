import SwiftUI

// 点菜单栏图标弹出的面板。
// 不用 @State / @FocusState：仅装命令行工具时 SwiftUI 宏插件不可用，界面状态放在 PanelState。

final class PanelState: ObservableObject {
    enum Page { case main, add }
    @Published var page: Page = .main
    @Published var query = ""
    @Published var customName = ""
    @Published var customResolution = ""
    @Published var error = ""
    @Published var hovered: String?

    func reset(page: Page) {
        self.page = page
        query = ""
        customName = ""
        customResolution = ""
        error = ""
        hovered = nil
    }
}

struct PanelView: View {
    @ObservedObject var controller: Controller
    @ObservedObject var store: DeviceStore
    @ObservedObject var state: PanelState

    var body: some View {
        Group {
            switch state.page {
            case .main: MainPage(controller: controller, store: store, state: state)
            case .add: AddPage(store: store, state: state)
            }
        }
        .frame(width: 300)
    }
}

// MARK: 主页

private struct MainPage: View {
    @ObservedObject var controller: Controller
    @ObservedObject var store: DeviceStore
    @ObservedObject var state: PanelState

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            devices
            options
            footer
        }
        .padding(16)
    }

    private var header: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().fill(controller.isOn ? Color.accentColor : Color.primary.opacity(0.07))
                Image(systemName: controller.isOn ? "display.2" : "display")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(controller.isOn ? .white : .secondary)
            }
            .frame(width: 34, height: 34)

            VStack(alignment: .leading, spacing: 2) {
                Text("虚拟屏").font(.system(size: 13, weight: .semibold))
                Text(controller.statusText)
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .foregroundColor(.secondary)
            }
            Spacer()
            Toggle("虚拟屏", isOn: Binding(get: { controller.isOn }, set: { _ in controller.toggleFromUser() }))
                .toggleStyle(.switch)
                .labelsHidden()
                .disabled(!controller.hasDevices)
        }
    }

    private var devices: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                SectionTitle(text: "设备")
                Spacer()
                Button { state.reset(page: .add) } label: {
                    Image(systemName: "plus").font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.borderless)
                .help("添加设备")
            }
            Card {
                if store.devices.isEmpty {
                    VStack(spacing: 8) {
                        Text("还没有设备").font(.system(size: 12)).foregroundColor(.secondary)
                        Button("添加设备") { state.reset(page: .add) }.controlSize(.small)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                } else {
                    VStack(spacing: 0) {
                        ForEach(store.devices) { d in
                            DeviceRow(device: d,
                                      selected: d.id == store.selected?.id,
                                      hovered: state.hovered == d.id,
                                      onSelect: { store.select(d.id) },
                                      onRemove: { store.remove(d.id) },
                                      onHover: { inside in
                                          if inside { state.hovered = d.id } else if state.hovered == d.id { state.hovered = nil }
                                      })
                        }
                    }
                }
            }
        }
    }

    private var options: some View {
        Card {
            VStack(spacing: 0) {
                OptionRow(title: "连接 UU 远程时自动开关",
                          isOn: Binding(get: { controller.autoUU }, set: { controller.setAutoUU($0) }))
                Divider().padding(.horizontal, 8)
                OptionRow(title: "登录时启动",
                          isOn: Binding(get: { controller.launchAtLogin }, set: { controller.setLaunchAtLogin($0) }))
            }
        }
    }

    private var footer: some View {
        HStack {
            Text("⌃⌥⌘V 开关虚拟屏")
                .font(.system(size: 11))
                .foregroundColor(.secondary.opacity(0.8))
            Spacer()
            Menu {
                Button("打开日志") { controller.openLog() }
                Button("关于 UU 虚拟屏") { controller.showAbout() }
                Divider()
                Button("退出") { controller.quit() }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("更多")
        }
    }
}

private struct DeviceRow: View {
    let device: MyDevice
    let selected: Bool
    let hovered: Bool
    let onSelect: () -> Void
    let onRemove: () -> Void
    let onHover: (Bool) -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 14))
                .foregroundColor(selected ? .accentColor : .secondary.opacity(0.5))
            VStack(alignment: .leading, spacing: 1) {
                Text(device.displayName).font(.system(size: 13)).lineLimit(1)
                Text(device.screenLabel)
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .foregroundColor(.secondary)
            }
            Spacer(minLength: 4)
            if hovered {
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 13))
                }
                .buttonStyle(.plain)
                .foregroundColor(.secondary.opacity(0.7))
                .help("删除")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 6).fill(hovered ? Color.primary.opacity(0.06) : .clear))
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
        .onHover(perform: onHover)
        .contextMenu {
            Button("使用", action: onSelect).disabled(selected)
            Button("删除", action: onRemove)
        }
    }
}

private struct OptionRow: View {
    let title: String
    let isOn: Binding<Bool>

    var body: some View {
        HStack {
            Text(title).font(.system(size: 13))
            Spacer()
            Toggle(title, isOn: isOn)
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
    }
}

// MARK: 添加设备

private struct AddPage: View {
    @ObservedObject var store: DeviceStore
    @ObservedObject var state: PanelState

    private struct PresetGroup: Identifiable {
        let id: String
        let devices: [DevicePreset]
    }

    private var groups: [PresetGroup] {
        let q = state.query.trimmingCharacters(in: .whitespaces).lowercased()
        return Devices.groups.compactMap { g in
            let list = g.devices.filter { p in
                q.isEmpty || p.name.lowercased().contains(q) || p.screen.label.contains(q) || p.screen.argument.contains(q)
            }
            return list.isEmpty ? nil : PresetGroup(id: g.title, devices: list)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 4) {
                Button { state.reset(page: .main) } label: {
                    Image(systemName: "chevron.left").font(.system(size: 12, weight: .semibold))
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .help("返回")
                Text("添加设备").font(.system(size: 13, weight: .semibold))
                Spacer()
            }

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundColor(.secondary)
                TextField("搜索", text: $state.query, prompt: Text("搜索名称或分辨率"))
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                if !state.query.isEmpty {
                    Button { state.query = "" } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 12))
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(.secondary.opacity(0.7))
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.06)))

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if groups.isEmpty {
                        Text("没有找到，可以在下方手动添加")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 24)
                    }
                    ForEach(groups) { g in
                        VStack(alignment: .leading, spacing: 2) {
                            SectionTitle(text: g.id).padding(.horizontal, 8).padding(.bottom, 2)
                            ForEach(g.devices, id: \.id) { p in presetRow(p) }
                        }
                    }
                }
                .padding(.vertical, 2)
            }
            .frame(height: 250)

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                SectionTitle(text: "手动添加")
                HStack(spacing: 6) {
                    TextField("名称", text: $state.customName, prompt: Text("名称"))
                        .textFieldStyle(.roundedBorder)
                    TextField("分辨率", text: $state.customResolution, prompt: Text("2520x1680"))
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 92)
                        .onSubmit(addCustom)
                    Button("添加", action: addCustom)
                        .disabled(state.customResolution.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                Text(state.error.isEmpty ? "填屏幕像素（宽x高，偶数），按 HiDPI 创建" : state.error)
                    .font(.system(size: 11))
                    .foregroundColor(state.error.isEmpty ? .secondary : .red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
    }

    private func presetRow(_ p: DevicePreset) -> some View {
        let added = store.devices.contains { $0.id == p.id }
        let key = "preset-" + p.id
        let hovered = state.hovered == key && !added
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(p.name).font(.system(size: 13)).lineLimit(1)
                Text(p.screen.label).font(.system(size: 11)).monospacedDigit().foregroundColor(.secondary)
            }
            Spacer(minLength: 4)
            if added {
                Text("已添加").font(.system(size: 11)).foregroundColor(.secondary)
            } else {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 15))
                    .foregroundColor(hovered ? .accentColor : .secondary.opacity(0.45))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 6).fill(hovered ? Color.primary.opacity(0.06) : .clear))
        .contentShape(Rectangle())
        .onTapGesture {
            guard !added else { return }
            store.add(preset: p)
            store.select(p.id)
            state.reset(page: .main)
        }
        .onHover { inside in
            if inside { state.hovered = key } else if state.hovered == key { state.hovered = nil }
        }
    }

    private func addCustom() {
        guard let r = Resolution.parse(state.customResolution.trimmingCharacters(in: .whitespaces)) else {
            state.error = "格式为 宽x高，宽 640–7680、高 480–7680，均为偶数"
            return
        }
        store.select(store.addCustom(name: state.customName, resolution: r))
        state.reset(page: .main)
    }
}

// MARK: 通用

private struct SectionTitle: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .foregroundColor(.secondary)
    }
}

private struct Card<Content: View>: View {
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        content
            .padding(4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 9)
                    .fill(Color.primary.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9)
                    .strokeBorder(Color.primary.opacity(0.06))
            )
    }
}
