# uu-vdisplay

macOS 菜单栏小工具：一键创建 HiDPI 虚拟屏，并让实体屏镜像它，使远程控制画面匹配主控设备（平板、手机、另一台电脑）的分辨率。关闭后虚拟屏移除，实体屏取消镜像。

适合实体屏是竖屏或分辨率与主控设备差别大、远控画面又小又不铺满的情况。

## 功能

- 点菜单栏图标打开设置面板：虚拟屏开关、设备列表、自动开关、登录时启动；右键图标显示开关、日志、关于和退出
- 全局快捷键 ⌃⌥⌘V 开关虚拟屏
- 设备从预设中搜索添加（OPPO Pad Mini、iPad mini / Air / Pro、iPhone Duo 展开、MacBook Air / Pro 等），或手动填写名称和分辨率。均为 HiDPI；MacBook 按刘海以下的全屏区域，MacBook Air 按系统默认缩放
- 可选：检测到 UU 远程会话时自动开启，断开约 3 秒后自动关闭
- 登录时启动

## 要求

- macOS 13 及以上；仅在 macOS 27（Apple 芯片）上测试过
- 使用 CoreGraphics 私有类 `CGVirtualDisplay`，系统升级后可能失效

## 下载安装

1. 在 [Releases](https://github.com/itsmaiGe/uu-vdisplay/releases) 下载最新的 `UU-vdisplay-<版本>.dmg`。
2. 打开 DMG，把「UU 虚拟屏」拖到“应用程序”。
3. 程序未经 Apple 公证，首次打开会被拦截。去“系统设置 → 隐私与安全性”，在页面下方点“仍要打开”；或在终端执行：

   ```sh
   xattr -dr com.apple.quarantine "/Applications/UU 虚拟屏.app"
   ```

4. 程序在菜单栏显示一个显示器图标，没有程序坞图标和主窗口。

## 从源码编译

需要 Xcode 命令行工具（`xcode-select --install`）。

```sh
./build.sh      # 生成 build/UU 虚拟屏.app
./package.sh    # 生成 dist/UU-vdisplay-<版本>.dmg
```

版本号在 `VERSION` 文件。图标由 `swift scripts/make-icon.swift` 生成。

## 使用

1. 首次打开会弹出设置面板的“添加设备”页，搜索并添加你的主控设备。之后点图标打开面板，点 + 继续添加；鼠标移到设备上可删除。
2. 远程连上后，在面板里打开虚拟屏开关，或按 ⌃⌥⌘V。
3. 断开前关闭开关。忘了关的话，回到本机再关即可。
4. 用 UU 远程的话，打开“连接 UU 远程时自动开关”，连接和断开都不用手动操作。

命令行查看状态：

```sh
"/Applications/UU 虚拟屏.app/Contents/MacOS/uu-vdisplay" status
```

日志：`~/Library/Logs/uu-vdisplay.log`

## 工作方式

- 虚拟屏由程序启动的子进程（`uu-vdisplay --hold 宽x高 --parent 主程序PID`）创建和持有，子进程退出即移除虚拟屏。稳定后子进程停止定时器（零轮询），靠内核事件监听主程序退出、显示器回调触发补齐。
- 主程序意外退出时，子进程会自行移除虚拟屏并退出。
- UU 远程检测：被控进程 `UURemoteServer` 仅在真实会话期间持有阻止显示器休眠的电源断言（`PreventUserIdleDisplaySleep`），程序每 2.5 秒通过轻量系统汇总接口做前置判断。不读日志，不需要额外权限，也不会受 UU 后台周期性网络探测干扰。
- 切换抓屏：UU 等远控软件在连接开始时选定主屏抓取，之后实体屏变成镜像也不会换屏，画面会卡住。因此虚拟屏镜像建好后，程序会用私有接口 `CGSConfigureDisplayEnabled` 把其他显示器停用约 1 秒再恢复，让远控软件改抓虚拟屏。这期间实体屏会黑 1–2 秒。停用前会把显示器记录在 `~/Library/Caches/io.github.itsmaige.uu-vdisplay/disabled-displays`；子进程异常退出时，主程序或下次启动时据此恢复。

## 已知限制

- 已测试：Mac mini + 一台外接显示器（单块实体屏），主控端为 OPPO Pad Mini、MacBook Air。
- 未测试：HDMI 欺骗器、只有内建屏的 MacBook、DisplayLink 显示器、隔空播放和随航副屏、多块外接屏、Intel Mac。欢迎在 Issues 反馈。
- 有多块实体屏时，原有的屏幕排列和镜像关系在关闭后不会还原，需要在“系统设置 → 显示器”里重新调整。
- 如果主程序和子进程在实体屏被停用的约 1 秒内同时被强制结束，实体屏会保持黑屏，直到再次打开本程序；也可以重新插拔显示器线或注销重新登录。

## 许可证

MIT，见 [LICENSE](LICENSE)。
