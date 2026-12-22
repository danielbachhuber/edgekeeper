import Foundation
import IOKit.pwr_mgt

/// Stops the Mac from idle-sleeping while Edgekeeper is on, the same way
/// KeepingYouAwake and `caffeinate -i` do. The display can still sleep.
final class KeepAwake {
    private var assertionID: IOPMAssertionID = 0
    private(set) var isHeld = false

    func hold() {
        guard !isHeld else { return }
        let result = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "Edgekeeper is keeping Universal Control linked" as CFString,
            &assertionID)
        isHeld = (result == kIOReturnSuccess)
    }

    func release() {
        guard isHeld else { return }
        IOPMAssertionRelease(assertionID)
        isHeld = false
    }
}
