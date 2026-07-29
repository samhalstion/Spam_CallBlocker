import Foundation
import CallKit

/// Call Directory extension entry point. iOS invokes this when the app calls
/// CXCallDirectoryManager.reloadExtension. It registers:
///   - blocking entries (only when the kill switch allows blocking, and never
///     for allow-listed numbers)
///   - identification entries ("Likely Spam" labels) for suspect numbers
///
/// CallKit requires phone numbers in ascending numeric order — both loops
/// sort before adding.
final class CallDirectoryHandler: CXCallDirectoryProvider {

    override func beginRequest(with context: CXCallDirectoryExtensionContext) {
        context.delegate = self

        let allowed = Set(SharedStore.allowList.compactMap(SharedStore.directoryNumber(fromE164:)))

        if SharedStore.blockingEnabled {
            addBlockingEntries(to: context, excluding: allowed)
        }
        addIdentificationEntries(to: context, excluding: allowed)

        context.completeRequest()
    }

    private func addBlockingEntries(
        to context: CXCallDirectoryExtensionContext,
        excluding allowed: Set<CXCallDirectoryPhoneNumber>
    ) {
        let numbers = SharedStore.blockList.keys
            .compactMap(SharedStore.directoryNumber(fromE164:))
            .filter { !allowed.contains($0) }
            .sorted()

        for number in numbers {
            context.addBlockingEntry(withNextSequentialPhoneNumber: number)
        }
    }

    private func addIdentificationEntries(
        to context: CXCallDirectoryExtensionContext,
        excluding allowed: Set<CXCallDirectoryPhoneNumber>
    ) {
        // When blocking is disabled, blocked numbers fall back to labels so
        // the owner still sees the warning but the call rings through.
        var labels: [CXCallDirectoryPhoneNumber: String] = [:]
        for (e164, label) in SharedStore.labelList {
            if let n = SharedStore.directoryNumber(fromE164: e164), !allowed.contains(n) {
                labels[n] = label
            }
        }
        if !SharedStore.blockingEnabled {
            for (e164, _) in SharedStore.blockList {
                if let n = SharedStore.directoryNumber(fromE164: e164), !allowed.contains(n) {
                    labels[n] = "Likely Spam"
                }
            }
        }

        for number in labels.keys.sorted() {
            context.addIdentificationEntry(
                withNextSequentialPhoneNumber: number,
                label: labels[number] ?? "Likely Spam"
            )
        }
    }
}

extension CallDirectoryHandler: CXCallDirectoryExtensionContextDelegate {
    func requestFailed(for extensionContext: CXCallDirectoryExtensionContext, withError error: Error) {
        // Failures are visible to the app via CXCallDirectoryManager's
        // getEnabledStatus; nothing to persist here.
    }
}
