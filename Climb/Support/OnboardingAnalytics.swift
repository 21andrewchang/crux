import Foundation

/// Where the old onboarding funnel used to be reported, screen by screen. Analytics is
/// now the one number Crux's own server keeps (`Pulse`); these are left as no-ops so
/// the parked onboarding screens still compile unchanged.
enum OnboardingAnalytics {
    static func step(_ step: String, stage: String, index: Int, label: String) {}
    static func completed() {}
    static func reset() {}
}
