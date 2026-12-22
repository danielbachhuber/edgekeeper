import Foundation

/// Restarts the Continuity services that Universal Control depends on.
/// All of them run as the logged-in user, so no admin rights are needed,
/// and macOS relaunches each one right away.
///
/// `launchctl kickstart` is not used: System Integrity Protection blocks it
/// for Apple's launch agents.
enum ServiceRestarter {
    /// `rapportd` and `sharingd` find nearby devices over Bluetooth and Wi-Fi.
    /// AirDrop and Handoff pause for a few seconds while they restart.
    static func restartDiscovery() {
        killall(["rapportd", "sharingd"])
    }

    /// Universal Control itself. The link drops for every connected device.
    static func restartUniversalControl() {
        killall(["UniversalControl"])
    }

    private static func killall(_ names: [String]) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        p.arguments = names
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
    }
}
