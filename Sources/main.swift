import AppKit

let arguments = CommandLine.arguments

// 子进程：持有虚拟屏，见 Hold.swift
// 用法：--hold 宽x高 --parent 父进程PID
if arguments.count >= 2, arguments[1] == "--hold" {
    guard arguments.count == 5, arguments[3] == "--parent",
          let r = Resolution.parse(arguments[2]), let parent = pid_t(arguments[4]) else {
        FileHandle.standardError.write("用法：--hold 宽x高 --parent 父进程PID\n".data(using: .utf8)!)
        exit(2)
    }
    runHold(r, parent: parent)
}

// 调试：打印远控状态与显示器信息
if arguments.count >= 2, arguments[1] == "status" {
    print("uu_session=\(UUDetector().sessionActive().map(String.init) ?? "unknown")")
    let pending = DisplayGuard.pending()
    if !pending.isEmpty { print("pending_restore=\(pending)") }
    print(describeDisplays())
    exit(0)
}

if let id = Bundle.main.bundleIdentifier,
   NSRunningApplication.runningApplications(withBundleIdentifier: id)
       .contains(where: { $0.processIdentifier != getpid() }) {
    exit(0)
}

let app = NSApplication.shared
let controller = Controller()
sharedController = controller
app.delegate = controller
app.setActivationPolicy(.accessory)
app.run()
