import AppKit

/// Undocumented Touch Bar APIs (same ones MTMR / Pock use) that let a background app
/// show a system-wide Touch Bar and put an item in the Control Strip.
/// Resolved at runtime, so nothing links against the private framework.
enum PrivateTouchBar {
    private typealias SetPresenceFn = @convention(c) (NSString, Bool) -> Void

    private static let setControlStripPresence: SetPresenceFn? = {
        let path = "/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation"
        guard
            let handle = dlopen(path, RTLD_LAZY),
            let symbol = dlsym(handle, "DFRElementSetControlStripPresenceForIdentifier")
        else { return nil }
        return unsafeBitCast(symbol, to: SetPresenceFn.self)
    }()

    static func addToControlStrip(_ item: NSTouchBarItem) {
        callClassMethod(on: NSTouchBarItem.self, "addSystemTrayItem:", item)
        setControlStripPresence?(item.identifier.rawValue as NSString, true)
    }

    /// Another app's item (e.g. Sogou input's) can take the Control Strip slot; this takes it back.
    static func reassertControlStripPresence(_ item: NSTouchBarItem) {
        setControlStripPresence?(item.identifier.rawValue as NSString, true)
    }

    static func removeFromControlStrip(_ item: NSTouchBarItem) {
        setControlStripPresence?(item.identifier.rawValue as NSString, false)
        callClassMethod(on: NSTouchBarItem.self, "removeSystemTrayItem:", item)
    }

    /// TouchBarServer runs as root, so look it up with sysctl (proc_name can't read it).
    static func touchBarServerPID() -> pid_t? {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0 else { return nil }
        var procs = [kinfo_proc](repeating: kinfo_proc(), count: size / MemoryLayout<kinfo_proc>.stride + 16)
        size = procs.count * MemoryLayout<kinfo_proc>.stride
        guard sysctl(&mib, 3, &procs, &size, nil, 0) == 0 else { return nil }
        return procs.prefix(size / MemoryLayout<kinfo_proc>.stride).first { proc in
            var comm = proc.kp_proc.p_comm
            return withUnsafeBytes(of: &comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
                == "TouchBarServer"
        }?.kp_proc.p_pid
    }

    static func present(_ touchBar: NSTouchBar, trayIdentifier: NSTouchBarItem.Identifier) {
        callClassMethod(
            on: NSTouchBar.self,
            "presentSystemModalTouchBar:systemTrayItemIdentifier:",
            touchBar,
            trayIdentifier.rawValue as NSString
        )
    }

    static func minimize(_ touchBar: NSTouchBar) {
        callClassMethod(on: NSTouchBar.self, "minimizeSystemModalTouchBar:", touchBar)
    }

    private static func callClassMethod(
        on cls: AnyClass, _ name: String, _ first: Any, _ second: Any? = nil
    ) {
        let selector = NSSelectorFromString(name)
        guard let object = cls as AnyObject as? NSObjectProtocol, object.responds(to: selector)
        else {
            NSLog("TouchBarCompanion: private API \(name) unavailable")
            return
        }
        if let second {
            _ = object.perform(selector, with: first, with: second)
        } else {
            _ = object.perform(selector, with: first)
        }
    }
}
