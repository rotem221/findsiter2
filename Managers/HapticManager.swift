import UIKit

/// Centralized manager for providing Apple-style haptic feedback throughout the app.
struct HapticManager {
    static let shared = HapticManager()
    
    private init() {}
    
    /// Trigger a standard impact feedback.
    /// - Parameter style: The impact style (light, medium, heavy, soft, rigid).
    func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        let generator = UIImpactFeedbackGenerator(style: style)
        generator.prepare()
        generator.impactOccurred()
    }
    
    /// Trigger a notification feedback (success, error, warning).
    /// - Parameter type: The notification type.
    func notification(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(type)
    }
    
    /// Trigger a selection change feedback (subtle).
    func selection() {
        let generator = UISelectionFeedbackGenerator()
        generator.prepare()
        generator.selectionChanged()
    }
}
