import Darwin
import Foundation

/// 判断 UU 远程是否在会话中：被控进程 UURemoteServer 仅在会话期间持有 UDP 套接字或 TCP 监听套接字。
/// 返回 nil 表示读取失败、无法判断（调用方应保持原状态）。
final class UUDetector {
    static let serverName = "UURemoteServer"
    private var cachedPID: pid_t = 0

    private func serverPID() -> pid_t? {
        var name = [CChar](repeating: 0, count: 64)
        if cachedPID > 0, proc_name(cachedPID, &name, UInt32(name.count)) > 0,
           String(cString: name) == Self.serverName { return cachedPID }
        cachedPID = 0
        var pids = [pid_t](repeating: 0, count: 4096)
        let n = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        guard n > 0 else { return nil }
        for pid in pids.prefix(Int(n)) where pid > 0 {
            if proc_name(pid, &name, UInt32(name.count)) > 0, String(cString: name) == Self.serverName {
                cachedPID = pid
                return pid
            }
        }
        return nil
    }

    func sessionActive() -> Bool? {
        guard let pid = serverPID() else { return false }
        let size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard size > 0 else { return nil }
        var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(size) / MemoryLayout<proc_fdinfo>.size + 16)
        let got = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &fds, Int32(fds.count * MemoryLayout<proc_fdinfo>.size))
        guard got > 0 else { return nil }
        for fd in fds.prefix(Int(got) / MemoryLayout<proc_fdinfo>.size) where fd.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
            var info = socket_fdinfo()
            let r = proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDSOCKETINFO, &info, Int32(MemoryLayout<socket_fdinfo>.size))
            guard r == Int32(MemoryLayout<socket_fdinfo>.size) else { continue }
            let s = info.psi
            guard s.soi_family == AF_INET || s.soi_family == AF_INET6 else { continue }
            if s.soi_protocol == IPPROTO_UDP { return true }
            if s.soi_kind == Int32(SOCKINFO_TCP), s.soi_proto.pri_tcp.tcpsi_state == Int32(TSI_S_LISTEN) { return true }
        }
        return false
    }
}
