import Foundation
import Observation

@Observable
@MainActor
public final class ReviewPromptService: Sendable {
    public static let shared = ReviewPromptService()

    nonisolated public static let milestonesDefaultsKey = "reelmind_positive_milestones"
    nonisolated public static let lastReviewRequestDefaultsKey = "reelmind_last_review_request_ts"

    /// Observable trigger consumed by the root view to present the system
    /// review prompt (`@Environment(\.requestReview)`) and track the event.
    public private(set) var pendingReviewRequest: Bool = false

    /// Allows tests (or the app) to supply an isolated `UserDefaults` instance.
    public init(userDefaults: UserDefaults = .appGroup) {
        self.userDefaults = userDefaults
    }

    @ObservationIgnored private let userDefaults: UserDefaults

    private var positiveMilestones: Int {
        userDefaults.integer(forKey: Self.milestonesDefaultsKey)
    }

    private var lastReviewRequestTS: TimeInterval {
        userDefaults.double(forKey: Self.lastReviewRequestDefaultsKey)
    }

    /// Records a positive achievement. Returns `true` (and raises
    /// `pendingReviewRequest`) once the milestone threshold is reached and the
    /// cooldown has elapsed.
    @discardableResult
    public func recordPositiveMilestone(
        threshold: Int = 3,
        cooldownDays: Int = 60,
        now: Date = Date()
    ) -> Bool {
        let count = positiveMilestones + 1
        userDefaults.set(count, forKey: Self.milestonesDefaultsKey)

        if count >= threshold {
            let lastTS = lastReviewRequestTS
            if lastTS == 0 || now.timeIntervalSince1970 - lastTS >= Double(cooldownDays) * 86400 {
                userDefaults.set(now.timeIntervalSince1970, forKey: Self.lastReviewRequestDefaultsKey)
                pendingReviewRequest = true
                return true
            }
        }
        return false
    }

    /// Clears the pending trigger after the root view has presented the
    /// system review request. Returns whether a request was pending.
    @discardableResult
    public func consumePendingReviewRequest() -> Bool {
        guard pendingReviewRequest else { return false }
        pendingReviewRequest = false
        return true
    }

    /// Resets milestone count, cooldown timestamp and any pending trigger.
    /// Called when all local vault data is purged.
    public func reset() {
        userDefaults.removeObject(forKey: Self.milestonesDefaultsKey)
        userDefaults.removeObject(forKey: Self.lastReviewRequestDefaultsKey)
        pendingReviewRequest = false
    }
}
