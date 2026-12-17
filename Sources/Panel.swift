import SwiftUI

// 点菜单栏图标弹出的面板；不用 @State / @FocusState 以兼容仅装命令行工具的编译环境。

final class PanelState: ObservableObject {
    enum Page { case main, add }
    enum AddTab { case preset, custom }
    @Published var page: Page = .main
    @Published var addTab: AddTab = .preset
    @Published var query = ""
    @Published var customName = ""
    @Published var customWidth = ""
    @Published var customHeight = ""
    @Published var error = ""
    @Published var hovered: String?

    func reset(page: Page) {
        self.page = page; addTab = .preset
        query = ""; customName = ""; customWidth = ""; customHeight = ""; error = ""; hovered = nil
    }
    func hover(_ id: String, _ inside: Bool) { if inside { hovered = id } else if hovered == id { hovered = nil } }

    var parsedCustom: Resolution? {
        let w = customWidth.trimmingCharacters(in: .whitespaces), h = customHeight.trimmingCharacters(in: .whitespaces)
        if h.isEmpty, w.contains(where: { "xX×*".contains($0) }) { return Resolution.parse(w) }
        return !w.isEmpty && !h.isEmpty ? Resolution.parse("\(w)x\(h)") : nil
    }
    var hasCustomInput: Bool { !(customWidth + customHeight).trimmingCharacters(in: .whitespaces).isEmpty }

    func switchToCustom(from q: String) {
        let t = q.trimmingCharacters(in: .whitespaces)
        addTab = .custom; error = ""; hovered = nil
        if let r = Resolution.parse(t) { customWidth = "\(r.width)"; customHeight = "\(r.height)" } else if !t.isEmpty { customName = t }
    }
}

struct PanelView: View {
    @ObservedObject var controller: Controller
    @ObservedObject var store: DeviceStore
    @ObservedObject var state: PanelState
    @Environment(\.colorScheme) private var scheme

    var body: some View { Group { if state.page == .main { mainPage } else { addPage } }.frame(width: 292) }

    // MARK: 主页

    private var mainPage: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                ZStack {
                    if controller.isOn { Circle().fill(LinearGradient(colors: [.accentColor, .accentColor.opacity(0.88)], startPoint: .top, endPoint: .bottom)).shadow(color: .accentColor.opacity(0.20), radius: 3, y: 1) }
                    else { Circle().fill(Color.primary.opacity(0.07)) }
                    Image(systemName: controller.isOn ? "display.2" : "display").font(.system(size: 14, weight: controller.isOn ? .semibold : .medium)).foregroundColor(controller.isOn ? .white : .secondary)
                }.frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text("虚拟屏").font(.system(size: 13.5, weight: .semibold))
                    HStack(spacing: 5) {
                        if controller.isOn { Circle().fill(Color(nsColor: .systemGreen)).frame(width: 6, height: 6) }
                        Text(controller.statusText).font(.system(size: 11)).monospacedDigit().foregroundColor(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                switchControl(controller.isOn, regular: true, disabled: !controller.hasDevices, label: "虚拟屏开关") { controller.toggleFromUser() }
            }.padding(.horizontal, 14).padding(.top, 13).padding(.bottom, 12)
            divider; devicesSection; divider
            VStack(spacing: 1) {
                optionRow("opt-auto", "连接 UU 远程时自动开关", controller.autoUU) { controller.setAutoUU(!controller.autoUU) }
                optionRow("opt-login", "登录时启动", controller.launchAtLogin) { controller.setLaunchAtLogin(!controller.launchAtLogin) }
            }.padding(.horizontal, 6).padding(.vertical, 6)
            divider
            HStack(spacing: 6) {
                HStack(spacing: 5) {
                    Text("⌃⌥⌘V").font(.system(size: 10, weight: .medium, design: .rounded)).foregroundColor(.secondary).padding(.horizontal, 5).padding(.vertical, 2).background(rrect(4).fill(Color.primary.opacity(0.06)))
                    Text("开关").font(.system(size: 11)).foregroundColor(.secondary.opacity(0.85))
                }
                Spacer()
                Menu {
                    Button("打开日志") { controller.openLog() }; Button("关于 UU 虚拟屏") { controller.showAbout() }; Divider(); Button("退出") { controller.quit() }
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: 12, weight: .semibold)).foregroundColor(state.hovered == "btn-more" ? .primary : .secondary)
                        .frame(width: 24, height: 20).background(rrect(5).fill(state.hovered == "btn-more" ? Color.primary.opacity(0.07) : .clear))
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("更多").onHover { state.hover("btn-more", $0) }
            }.padding(.horizontal, 14).padding(.vertical, 8)
        }
    }

    private var devicesSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("设备").font(.system(size: 11, weight: .semibold)).foregroundColor(.secondary)
                Spacer()
                Button { state.reset(page: .add) } label: {
                    HStack(spacing: 3) { Image(systemName: "plus").font(.system(size: 9.5, weight: .bold)); Text("添加").font(.system(size: 11, weight: .medium)) }
                        .foregroundColor(state.hovered == "btn-add" ? .primary : .secondary).padding(.horizontal, 6).padding(.vertical, 3)
                        .background(rrect(5).fill(state.hovered == "btn-add" ? Color.primary.opacity(0.07) : .clear))
                }.buttonStyle(.plain).padding(.trailing, -6).help("添加设备").onHover { state.hover("btn-add", $0) }
            }.padding(.horizontal, 14).padding(.top, 9).padding(.bottom, 2)
            if store.devices.isEmpty { emptyBlock("display", "尚未添加设备", "添加设备", filled: true) { state.reset(page: .add) }.padding(.vertical, 16) }
            else if store.devices.count > 5 { ScrollView { deviceList.padding(.bottom, 10) }.frame(height: 214).mask(bottomFade).padding(.bottom, 4) }
            else { deviceList.padding(.bottom, 8) }
        }
    }

    private var deviceList: some View {
        VStack(spacing: 2) {
            ForEach(store.devices) { d in
                let sel = d.id == store.selected?.id, hov = state.hovered == d.id
                listRow(key: d.id, icon: d.symbolName, iconSize: 28, glyphSize: 11.5,
                        bg: sel ? .accentColor : Color.primary.opacity(0.07), fg: sel ? .white : Color.primary.opacity(0.75),
                        title: d.displayName, titleWeight: sel ? .medium : .regular, subtitle: d.screenLabel,
                        hovered: hov, radius: 8, vPad: 6) {
                    ZStack {
                        if hov {
                            Button { store.remove(d.id) } label: {
                                iconCircle("xmark", size: 18, glyph: 8.5, weight: .bold, bg: Color.primary.opacity(0.08), fg: .secondary)
                            }.buttonStyle(.plain).help("删除")
                        } else if sel {
                            Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold)).foregroundColor(.accentColor)
                        }
                    }.frame(width: 20, height: 20)
                } onTap: { store.select(d.id) }
                .contextMenu { Button("使用") { store.select(d.id) }.disabled(sel); Button("删除") { store.remove(d.id) } }
            }
        }.padding(.horizontal, 6)
    }

    private func optionRow(_ key: String, _ title: String, _ isOn: Bool, action: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.system(size: 12.5))
            Spacer(minLength: 8)
            switchControl(isOn, regular: false, disabled: false, label: title, action: action)
        }.padding(.horizontal, 8).padding(.vertical, 6)
        .background(rrect(7).fill(state.hovered == key ? Color.primary.opacity(0.05) : .clear))
        .contentShape(Rectangle()).onTapGesture(perform: action).onHover { state.hover(key, $0) }
    }

    // MARK: 添加设备

    private var addPage: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Button { state.reset(page: .main) } label: {
                    Image(systemName: "chevron.left").font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(state.hovered == "btn-back" ? .primary : .secondary)
                        .frame(width: 24, height: 24).background(rrect(6).fill(state.hovered == "btn-back" ? Color.primary.opacity(0.07) : .clear))
                }.buttonStyle(.plain).help("返回").onHover { state.hover("btn-back", $0) }
                Text("添加设备").font(.system(size: 13, weight: .semibold))
                Spacer()
                HStack(spacing: 2) { tabButton("预设", .preset); tabButton("自定义", .custom) }
                    .padding(2).background(rrect(7).fill(Color.primary.opacity(0.06)))
            }.padding(.horizontal, 12).padding(.top, 11).padding(.bottom, 9)
            Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 0.5)
            if state.addTab == .preset { presetTab } else { customTab }
        }
    }

    private func tabButton(_ title: String, _ tab: PanelState.AddTab) -> some View {
        let active = state.addTab == tab
        return Button { state.addTab = tab; state.error = ""; state.hovered = nil } label: {
            Text(title).font(.system(size: 11, weight: active ? .medium : .regular))
                .foregroundColor(active ? .primary : .secondary).padding(.horizontal, 9).padding(.vertical, 3.5)
                .background(rrect(5.5).fill(active ? (scheme == .dark ? Color.white.opacity(0.14) : Color.white) : .clear)
                    .shadow(color: active ? .black.opacity(scheme == .dark ? 0.25 : 0.08) : .clear, radius: 1.5, y: 0.5))
        }.buttonStyle(.plain)
    }

    private var presetTab: some View {
        let q = state.query.trimmingCharacters(in: .whitespaces).lowercased()
        let groups: [(title: String, devices: [DevicePreset])] = Devices.groups.compactMap { g in
            let list = g.devices.filter { q.isEmpty || $0.name.lowercased().contains(q) || $0.screen.label.contains(q) || $0.screen.argument.contains(q) }
            return list.isEmpty ? nil : (g.title, list)
        }
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 11.5, weight: .medium)).foregroundColor(.secondary)
                TextField("搜索", text: $state.query, prompt: Text("搜索型号或分辨率")).textFieldStyle(.plain).font(.system(size: 12.5))
                if !state.query.isEmpty {
                    Button { state.query = "" } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 12)).foregroundColor(.secondary.opacity(0.7)) }.buttonStyle(.plain)
                }
            }.padding(.horizontal, 9).padding(.vertical, 6)
            .background(rrect(8).fill(Color.primary.opacity(0.06))).overlay(rrect(8).strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5))
            .padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 6)

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if groups.isEmpty {
                        emptyBlock("magnifyingglass", "没有找到匹配的预设", "改为自定义分辨率", filled: false) { state.switchToCustom(from: state.query) }.padding(.top, 44)
                    } else {
                        ForEach(groups, id: \.title) { g in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(g.title).font(.system(size: 10.5, weight: .semibold)).foregroundColor(.secondary).padding(.horizontal, 8).padding(.bottom, 2)
                                ForEach(g.devices, id: \.id) { p in
                                    let added = store.devices.contains { $0.id == p.id }, key = "preset-\(p.id)", hov = state.hovered == key && !added
                                    listRow(key: key, icon: p.category.symbolName, iconSize: 24, glyphSize: 10.5,
                                            bg: hov ? .accentColor.opacity(0.14) : Color.primary.opacity(0.06), fg: hov ? .accentColor : .secondary,
                                            title: p.name, titleWeight: .regular, subtitle: p.screen.label, dimmed: added, hovered: hov, radius: 7, vPad: 5.5) {
                                        if added {
                                            HStack(spacing: 3) { Image(systemName: "checkmark").font(.system(size: 9.5, weight: .semibold)); Text("已添加").font(.system(size: 10.5)) }.foregroundColor(.secondary.opacity(0.75))
                                        } else {
                                            iconCircle("plus", size: 20, glyph: 10, weight: .semibold, bg: hov ? .accentColor : Color.primary.opacity(0.07), fg: hov ? .white : .secondary)
                                        }
                                    } onTap: { guard !added else { return }; store.add(preset: p); store.select(p.id); state.reset(page: .main) }
                                }
                            }
                        }
                    }
                }.padding(.horizontal, 6).padding(.top, 4).padding(.bottom, 16)
            }.frame(height: 268).mask(bottomFade)
        }
    }

    private var customTab: some View {
        let preview = state.parsedCustom, canSubmit = state.hasCustomInput
        let wBind = Binding(get: { state.customWidth }, set: { v in
            state.error = ""
            let p = v.replacingOccurrences(of: "×", with: "x").replacingOccurrences(of: "X", with: "x").replacingOccurrences(of: "*", with: "x").split(separator: "x", maxSplits: 1)
            if p.count == 2 { state.customWidth = String(p[0]).trimmingCharacters(in: .whitespaces); state.customHeight = String(p[1]).trimmingCharacters(in: .whitespaces) }
            else { state.customWidth = v }
        })
        let hBind = Binding(get: { state.customHeight }, set: { state.error = ""; state.customHeight = $0 })
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                HStack { Text("设备名称").font(.system(size: 11, weight: .medium)).foregroundColor(.secondary); Spacer(); Text("选填").font(.system(size: 10.5)).foregroundColor(.secondary.opacity(0.7)) }
                inputBox { TextField("设备名称", text: $state.customName, prompt: Text("例如：书房显示器")).textFieldStyle(.plain).font(.system(size: 12.5)) }
            }
            VStack(alignment: .leading, spacing: 5) {
                Text("屏幕像素（宽 × 高）").font(.system(size: 11, weight: .medium)).foregroundColor(.secondary)
                HStack(spacing: 8) {
                    inputBox { TextField("宽", text: wBind, prompt: Text("2520")).textFieldStyle(.plain).font(.system(size: 12.5)).monospacedDigit().onSubmit(addCustom) }
                    Image(systemName: "multiply").font(.system(size: 10, weight: .semibold)).foregroundColor(.secondary.opacity(0.8))
                    inputBox { TextField("高", text: hBind, prompt: Text("1680")).textFieldStyle(.plain).font(.system(size: 12.5)).monospacedDigit().onSubmit(addCustom) }
                }
            }
            if let r = preview {
                HStack(spacing: 6) {
                    Image(systemName: "display").font(.system(size: 11, weight: .medium)).foregroundColor(.accentColor)
                    Text(verbatim: "HiDPI \(r.label) · 界面 \(r.width / 2)×\(r.height / 2)").font(.system(size: 11)).monospacedDigit().foregroundColor(.primary.opacity(0.85))
                }.padding(.horizontal, 9).padding(.vertical, 7).frame(maxWidth: .infinity, alignment: .leading).background(rrect(7).fill(Color.accentColor.opacity(0.08)))
            } else if !state.error.isEmpty {
                Text(state.error).font(.system(size: 11)).foregroundColor(Color(nsColor: .systemRed)).fixedSize(horizontal: false, vertical: true)
            } else {
                Text("宽 640–7680、高 480–7680，均为偶数，按 2× HiDPI 创建").font(.system(size: 10.5)).foregroundColor(.secondary.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
            }
            Button(action: addCustom) {
                Text("添加设备").font(.system(size: 12.5, weight: .medium)).foregroundColor(canSubmit ? .white : .secondary)
                    .frame(maxWidth: .infinity).frame(height: 30).background(rrect(7).fill(canSubmit ? Color.accentColor : Color.primary.opacity(0.08)))
            }.buttonStyle(.plain).disabled(!canSubmit).padding(.top, 2)
        }.padding(14)
    }

    private func addCustom() {
        guard let r = state.parsedCustom else { state.error = "请填写有效像素：宽 640–7680、高 480–7680，且均为偶数"; return }
        store.select(store.addCustom(name: state.customName, resolution: r)); state.reset(page: .main)
    }

    // MARK: 公共组件

    private func rrect(_ r: CGFloat) -> RoundedRectangle { RoundedRectangle(cornerRadius: r, style: .continuous) }
    private var divider: some View { Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 0.5).padding(.horizontal, 14) }
    private var bottomFade: some View { VStack(spacing: 0) { Color.black; LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 14) } }

    private func iconCircle(_ sym: String, size: CGFloat, glyph: CGFloat, weight: Font.Weight = .medium, bg: Color, fg: Color) -> some View {
        ZStack { Circle().fill(bg); Image(systemName: sym).font(.system(size: glyph, weight: weight)).foregroundColor(fg) }.frame(width: size, height: size)
    }

    private func emptyBlock(_ icon: String, _ text: String, _ btn: String, filled: Bool, action: @escaping () -> Void) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 18, weight: .light)).foregroundColor(.secondary.opacity(0.48))
            Text(text).font(.system(size: 12)).foregroundColor(.secondary)
            Button(action: action) {
                Text(btn).font(.system(size: 11.5, weight: .medium)).foregroundColor(filled ? .white : .accentColor)
                    .padding(.horizontal, filled ? 12 : 0).padding(.vertical, filled ? 5 : 0)
                    .background(rrect(6).fill(filled ? Color.accentColor : .clear))
            }.buttonStyle(.plain).padding(.top, 2)
        }.frame(maxWidth: .infinity)
    }

    private func listRow<T: View>(key: String, icon: String, iconSize: CGFloat, glyphSize: CGFloat, bg: Color, fg: Color,
                                  title: String, titleWeight: Font.Weight, subtitle: String, dimmed: Bool = false,
                                  hovered: Bool, radius: CGFloat, vPad: CGFloat, @ViewBuilder trailing: () -> T, onTap: @escaping () -> Void) -> some View {
        HStack(spacing: 9) {
            iconCircle(icon, size: iconSize, glyph: glyphSize, weight: titleWeight == .medium ? .semibold : .medium, bg: bg, fg: fg).opacity(dimmed ? 0.5 : 1)
            VStack(alignment: .leading, spacing: 1.5) {
                Text(title).font(.system(size: 12.5, weight: titleWeight)).foregroundColor(dimmed ? .secondary : .primary).lineLimit(1)
                Text(subtitle).font(.system(size: 10.5)).monospacedDigit().foregroundColor(.secondary.opacity(dimmed ? 0.7 : 1))
            }
            Spacer(minLength: 6)
            trailing()
        }.padding(.horizontal, 8).padding(.vertical, vPad)
        .background(rrect(radius).fill(hovered ? Color.primary.opacity(0.06) : .clear))
        .contentShape(Rectangle()).onTapGesture(perform: onTap).onHover { state.hover(key, $0) }
    }

    private func inputBox<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        content().padding(.horizontal, 9).padding(.vertical, 6.5).frame(maxWidth: .infinity, alignment: .leading)
            .background(rrect(7).fill(scheme == .dark ? Color.white.opacity(0.06) : Color.white.opacity(0.85))
                .shadow(color: scheme == .dark ? .clear : .black.opacity(0.03), radius: 1, y: 0.5))
            .overlay(rrect(7).strokeBorder(Color.primary.opacity(scheme == .dark ? 0.13 : 0.12), lineWidth: 0.5))
    }

    private func switchControl(_ isOn: Bool, regular: Bool, disabled: Bool, label: String, action: @escaping () -> Void) -> some View {
        let w: CGFloat = regular ? 36 : 28, h: CGFloat = regular ? 20 : 16
        return Button(action: action) {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule().fill(isOn ? Color.accentColor : Color.primary.opacity(0.16))
                    .overlay(Capsule().strokeBorder(Color.primary.opacity(isOn ? 0 : 0.06), lineWidth: 0.5))
                Circle().fill(Color.white).frame(width: h - 4, height: h - 4).shadow(color: .black.opacity(0.18), radius: 1.5, y: 0.75).padding(2)
            }.frame(width: w, height: h).animation(.spring(response: 0.22, dampingFraction: 0.82), value: isOn)
        }.buttonStyle(.plain).disabled(disabled).opacity(disabled ? 0.4 : 1)
        .accessibilityLabel(label).accessibilityValue(isOn ? "已开启" : "已关闭")
    }
}
