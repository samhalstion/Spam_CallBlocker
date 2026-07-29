import Foundation
import CallKit

/// Manages the Call Directory extension lifecycle and imports of external
/// spam-number datasets into the shared block/label lists.
enum BlockListManager {
    static let extensionID = "com.samhalstion.SpamCallBlocker.CallDirectoryExtension"

    /// Ask iOS to re-run the extension so list changes take effect.
    static func reloadExtension(completion: ((Error?) -> Void)? = nil) {
        CXCallDirectoryManager.sharedInstance.reloadExtension(
            withIdentifier: extensionID
        ) { error in
            DispatchQueue.main.async { completion?(error) }
        }
    }

    /// Whether the user has enabled the extension in
    /// Settings > Phone > Call Blocking & Identification.
    static func checkEnabledStatus(completion: @escaping (Bool) -> Void) {
        CXCallDirectoryManager.sharedInstance.getEnabledStatusForExtension(
            withIdentifier: extensionID
        ) { status, _ in
            DispatchQueue.main.async { completion(status == .enabled) }
        }
    }

    /// Import a spam-number dataset. Expected format: one E.164 number per
    /// line, optionally followed by a comma and "confirmed" or "reported".
    /// Confirmed entries go to the block list; everything else is labeled —
    /// consistent with the policy that blocking requires strong evidence.
    static func importDataset(from text: String) -> (blocked: Int, labeled: Int) {
        var block = SharedStore.blockList
        var label = SharedStore.labelList
        let allowed = Set(SharedStore.allowList)
        var counts = (blocked: 0, labeled: 0)

        for line in text.split(separator: "\n") {
            let parts = line.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            guard let number = parts.first, number.hasPrefix("+"), !allowed.contains(number) else { continue }
            if parts.count > 1, parts[1].lowercased() == "confirmed" {
                block[number] = "Confirmed spam (dataset)"
                counts.blocked += 1
            } else {
                label[number] = "Likely Spam"
                counts.labeled += 1
            }
        }

        SharedStore.blockList = block
        SharedStore.labelList = label
        reloadExtension()
        return counts
    }
}
