import Darwin
import Foundation
import IOKit.pwr_mgt

/// 判断 UU 远程是否在会话中：UURemoteServer 仅在真实会话期间持有 PreventUserIdleDisplaySleep。
/// 先查轻量汇总 IOPMCopyAssertionsStatus（约 0.02 ms），无阻止息屏断言时直接返回 false。
final class UUDetector {
    static let serverName = "UURemoteServer"
    private static let kDisplay = kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString
    private static let kNoDisplay = kIOPMAssertionTypeNoDisplaySleep as CFString
    private static let kType = kIOPMAssertionTypeKey as CFString
    private var cachedPID: pid_t = 0

    private static func cfInt(_ d: CFDictionary, _ k: CFString) -> Int32 {
        guard let p = CFDictionaryGetValue(d, Unmanaged.passUnretained(k).toOpaque()) else { return 0 }
        var v: Int32 = 0
        return CFNumberGetValue(unsafeBitCast(p, to: CFNumber.self), .sInt32Type, &v) ? v : 0
    }

    private func serverPID() -> pid_t? {
        var name = [CChar](repeating: 0, count: 64)
        if cachedPID > 0, proc_name(cachedPID, &name, 64) > 0, String(cString: name) == Self.serverName { return cachedPID }
        cachedPID = 0
        var pids = [pid_t](repeating: 0, count: 4096)
        let n = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        guard n > 0 else { return nil }
        for pid in pids.prefix(Int(n)) where pid > 0 && proc_name(pid, &name, 64) > 0 && String(cString: name) == Self.serverName {
            cachedPID = pid; return pid
        }
        return nil
    }

    func sessionActive() -> Bool? {
        var raw: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsStatus(&raw) == kIOReturnSuccess, let status = raw?.takeRetainedValue() else { return nil }
        if Self.cfInt(status, Self.kDisplay) == 0 && Self.cfInt(status, Self.kNoDisplay) == 0 { return false }
        guard let pid = serverPID() else { return false }
        var byPidRaw: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&byPidRaw) == kIOReturnSuccess, let byPid = byPidRaw?.takeRetainedValue() else { return nil }
        let key = NSNumber(value: pid) as CFNumber
        guard let arrPtr = CFDictionaryGetValue(byPid, Unmanaged.passUnretained(key).toOpaque()) else { return false }
        let arr = unsafeBitCast(arrPtr, to: CFArray.self)
        for i in 0..<CFArrayGetCount(arr) {
            let d = unsafeBitCast(CFArrayGetValueAtIndex(arr, i), to: CFDictionary.self)
            guard let t = CFDictionaryGetValue(d, Unmanaged.passUnretained(Self.kType).toOpaque()) else { continue }
            let ref = unsafeBitCast(t, to: CFTypeRef.self)
            if CFEqual(ref, Self.kDisplay) || CFEqual(ref, Self.kNoDisplay) { return true }
        }
        return false
    }
}
