import AppKit

let args = CommandLine.arguments
if args.count >= 2, args[1] == "--hold" {
    guard args.count == 5, args[3] == "--parent", let r = Resolution.parse(args[2]), let parent = pid_t(args[4]) else {
        FileHandle.standardError.write("用法：--hold 宽x高 --parent 父进程PID\n".data(using: .utf8)!); exit(2)
    }
    runHold(r, parent: parent)
}
if args.count >= 2, args[1] == "status" {
    print("uu_session=\(UUDetector().sessionActive().map(String.init) ?? "unknown")")
    let pending = DisplayGuard.pending()
    if !pending.isEmpty { print("pending_restore=\(pending)") }
    print(describeDisplays()); exit(0)
}
if let id = Bundle.main.bundleIdentifier,
   NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: { $0.processIdentifier != getpid() }) { exit(0) }

let app = NSApplication.shared, controller = Controller()
sharedController = controller; app.delegate = controller; app.setActivationPolicy(.accessory); app.run()
