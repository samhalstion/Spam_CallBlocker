import Foundation

/// Storage shared between the main app and the Call Directory extension via
/// the app group container. The extension is read-only in practice; the app
/// writes lists and settings here and then asks CallKit to reload.
enum SharedStore {
    static let appGroupID = "group.com.samhalstion.spamcallblocker"

    static var defaults: UserDefaults {
        UserDefaults(suiteName: appGroupID)!
    }

    // MARK: Keys

    private enum Key {
        static let blockList = "blockList"           // [String: String] e164 -> reason
        static let labelList = "labelList"           // [String: String] e164 -> label
        static let allowList = "allowList"           // [String] e164
        static let blockingEnabled = "blockingEnabled" // kill switch (false = label only)
    }

    // MARK: Kill switch

    /// When false, the extension registers no blocking entries — every
    /// suspect number is only labeled, never silently dropped.
    static var blockingEnabled: Bool {
        get { defaults.object(forKey: Key.blockingEnabled) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Key.blockingEnabled) }
    }

    // MARK: Lists

    /// Numbers to block outright. Only high-confidence, known-spam numbers
    /// belong here. Keyed by E.164 string, value is the reason shown in the log.
    static var blockList: [String: String] {
        get { defaults.dictionary(forKey: Key.blockList) as? [String: String] ?? [:] }
        set { defaults.set(newValue, forKey: Key.blockList) }
    }

    /// Numbers to label (e.g. "Likely Spam") but still ring.
    static var labelList: [String: String] {
        get { defaults.dictionary(forKey: Key.labelList) as? [String: String] ?? [:] }
        set { defaults.set(newValue, forKey: Key.labelList) }
    }

    /// Numbers that must never be blocked or labeled, regardless of any
    /// classifier or dataset signal.
    static var allowList: [String] {
        get { defaults.stringArray(forKey: Key.allowList) ?? [] }
        set { defaults.set(newValue, forKey: Key.allowList) }
    }

    // MARK: Helpers

    /// Parse an E.164 string ("+15551234567") into the numeric form CallKit
    /// requires (15551234567). Returns nil for anything non-numeric.
    static func directoryNumber(fromE164 e164: String) -> Int64? {
        let digits = e164.filter(\.isNumber)
        return Int64(digits)
    }
}
