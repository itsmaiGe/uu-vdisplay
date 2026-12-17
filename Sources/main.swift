import AppKit

let arguments = CommandLine.arguments

// 子进程：持有虚拟屏，见 Hold.swift
if arguments.count >= 3, arguments[1] == "--hold" {
    guard let r = Resolution.parse(arguments[2]) else { exit(2) }
    runHold(r)
}

// 调试：打印远控状态与显示器信息
if arguments.count >= 2, arguments[1] == "status" {
    print("uu_session=\(UUDetector().sessionActive())")
    print(describeDisplays())
    exit(0)
}

if let id = Bundle.main.bundleIdentifier,
   NSRunningApplication.runningApplications(withBundleIdentifier: id).count > 1 {
    exit(0)
}

let app = NSApplication.shared
let controller = Controller()
sharedController = controller
app.delegate = controller
app.setActivationPolicy(.accessory)
app.run()
