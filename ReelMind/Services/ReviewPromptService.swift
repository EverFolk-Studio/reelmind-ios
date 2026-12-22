import Foundation

@MainActor
public final class ReviewPromptService: Sendable {
    public static let shared = ReviewPromptService()

    /// Allows tests (or the app) to supply an isolated `UserDefaults` instance.
    public init(userDefaults: UserDefaults = .appGroup) {
        self.userDefaults = userDefaults
    }

    private let userDefaults: UserDefaults

    private var positiveMilestones: Int {
        userDefaults.integer(forKey: "reelmind_positive_milestones")
    }

    private var lastReviewRequestTS: TimeInterval {
        userDefaults.double(forKey: "reelmind_last_review_request_ts")
    }

    public func recordPositiveMilestone(threshold: Int = 3, cooldownDays: Int = 60, now: Date = Date()) -> Bool {
        var count = positiveMilestones + 1
        userDefaults.set(count, forKey: "reelmind_positive_milestones")

        if count >= threshold {
            let lastTS = lastReviewRequestTS
            if lastTS == 0 || now.timeIntervalSince1970 - lastTS >= Double(cooldownDays) * 86400 {
                userDefaults.set(now.timeIntervalSince1970, forKey: "reelmind_last_review_request_ts")
                return true
            }
        }
        return false
    }
}