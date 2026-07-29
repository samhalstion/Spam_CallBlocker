import Foundation

/// One classification outcome, mirrored from the lookup service's JSON
/// contract: {"decision", "confidence", "reason"}.
enum Decision: String, Codable, CaseIterable {
    case allow
    case label
    case block
}

struct CallDecision: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    let number: String        // E.164
    let decision: Decision
    let confidence: Double
    let reason: String
    let timestamp: Date

    /// Set when the owner corrects a decision from the log; corrections move
    /// the number onto the allow or block list and are the ground truth the
    /// service's cache should prefer.
    var correctedTo: Decision?
}
