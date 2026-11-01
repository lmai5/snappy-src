import ApplicationServices
import Darwin

/// Private window-server calls, loaded at runtime so a missing symbol degrades
/// gracefully instead of crashing. AltTab and yabai use the same calls.
enum SkyLight {
    private typealias SetFrontProcess = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, CGWindowID, UInt32) -> CGError
    private typealias PostEventRecord = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, UnsafeMutablePointer<UInt8>) -> CGError
    private typealias ProcessForPID = @convention(c) (pid_t, UnsafeMutablePointer<ProcessSerialNumber>) -> OSStatus

    private static let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    private static let setFront: SetFrontProcess? = symbol("_SLPSSetFrontProcessWithOptions", in: handle)
    private static let postEvent: PostEventRecord? = symbol("SLPSPostEventRecordTo", in: handle)
    private static let processForPID: ProcessForPID? = symbol("GetProcessForPID", in: UnsafeMutableRawPointer(bitPattern: -2)) // RTLD_DEFAULT

    private static func symbol<T>(_ name: String, in handle: UnsafeMutableRawPointer?) -> T? {
        guard let handle, let pointer = dlsym(handle, name) else { return nil }
        return unsafeBitCast(pointer, to: T.self)
    }

    /// Brings one window of an app to the front and makes it key, without raising the app's
    /// other windows (activating the app through public APIs raises all of them).
    static func focus(pid: pid_t, windowID: CGWindowID) -> Bool {
        guard let setFront, let postEvent, let processForPID else { return false }
        var psn = ProcessSerialNumber()
        guard processForPID(pid, &psn) == noErr,
              setFront(&psn, windowID, 0x200) == .success else { return false } // 0x200: user-generated

        // Two synthetic window-server events that make the window key.
        var bytes = [UInt8](repeating: 0, count: 0xF8)
        bytes[0x04] = 0xF8
        bytes[0x3A] = 0x10
        withUnsafeBytes(of: windowID) { bytes.replaceSubrange(0x3C..<0x40, with: $0) }
        for i in 0x20..<0x30 { bytes[i] = 0xFF }
        bytes[0x08] = 0x01
        _ = postEvent(&psn, &bytes)
        bytes[0x08] = 0x02
        _ = postEvent(&psn, &bytes)
        return true
    }
}
