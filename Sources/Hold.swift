import CoreGraphics
import Foundation

// 虚拟屏放在独立子进程持有：稳定后停止定时器（零轮询），靠 kqueue 监听父进程退出、显示器回调触发补齐。
private var holdSources: [AnyObject] = []
private var settleTimer: DispatchSourceTimer?
private var activeScreen: VirtualScreen?

private func armSettle() {
    guard settleTimer == nil, let screen = activeScreen else { return }
    let t = DispatchSource.makeTimerSource(queue: .main)
    t.schedule(deadline: .now() + 0.5, repeating: 0.5, leeway: .milliseconds(100))
    t.setEventHandler { if screen.settle() { settleTimer?.cancel(); settleTimer = nil } }
    t.resume(); settleTimer = t
}

private let displayChanged: CGDisplayReconfigurationCallBack = { _, flags, _ in
    guard !flags.contains(.beginConfigurationFlag) else { return }
    DispatchQueue.main.async { if activeScreen?.settle() == false { armSettle() } }
}

func runHold(_ resolution: Resolution, parent: pid_t) -> Never {
    let screen = VirtualScreen(resolution: resolution)
    activeScreen = screen
    let shutdown = { settleTimer?.cancel(); settleTimer = nil; screen.down(); exit(0) }
    let proc = DispatchSource.makeProcessSource(identifier: parent, eventMask: .exit, queue: .main)
    proc.setEventHandler(handler: shutdown); proc.resume(); holdSources.append(proc)
    guard getppid() == parent else { exit(0) }
    for sig in [SIGTERM, SIGINT, SIGHUP] {
        signal(sig, SIG_IGN)
        let s = DispatchSource.makeSignalSource(signal: sig, queue: .main)
        s.setEventHandler(handler: shutdown); s.resume(); holdSources.append(s)
    }
    guard screen.up() else { exit(1) }
    CGDisplayRegisterReconfigurationCallback(displayChanged, nil)
    if !screen.settle() { armSettle() }
    RunLoop.main.run()
    exit(0)
}
