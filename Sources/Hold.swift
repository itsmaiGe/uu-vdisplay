import Foundation

// 虚拟屏放在独立子进程中创建：同一进程内第二次创建时读不到新屏上线，镜像无法完成。
// 子进程退出即移除虚拟屏；父进程（菜单栏程序）意外退出时子进程自行退出。

private var signalSources: [DispatchSourceSignal] = []
private var settleTimer: DispatchSourceTimer?

func runHold(_ resolution: Resolution) -> Never {
    let screen = VirtualScreen(resolution: resolution)
    let parent = getppid()
    for sig in [SIGTERM, SIGINT, SIGHUP] {
        signal(sig, SIG_IGN)
        let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
        src.setEventHandler { screen.down(); exit(0) }
        src.resume()
        signalSources.append(src)
    }
    guard screen.up() else { exit(1) }
    let timer = DispatchSource.makeTimerSource(queue: .main)
    timer.schedule(deadline: .now() + 0.5, repeating: 0.5)
    timer.setEventHandler {
        if getppid() != parent { screen.down(); exit(0) }
        screen.settle()
    }
    timer.resume()
    settleTimer = timer
    RunLoop.main.run()
    exit(0)
}
