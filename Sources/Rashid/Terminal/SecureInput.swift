import AppKit
import Carbon

/// While a password is typed, no other app can read the keys. The Mac allows
/// this for one app at a time and only makes sense in front, so it is given
/// back at once.
enum SecureInput {
    private static var isOn = false

    static func update() {
        let pane = (NSApp.delegate as? AppDelegate)?.current?.workspace.active
        let isWanted = Settings.shared.securesPasswords && !Development.isScripted && NSApp.isActive && pane?.hidesInput == true && pane?.view.isActive == true
        guard isWanted != isOn else { return }
        isOn = isWanted
        if isWanted { EnableSecureEventInput() } else { DisableSecureEventInput() }
    }
}
