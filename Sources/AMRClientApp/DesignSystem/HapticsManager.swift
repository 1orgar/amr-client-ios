import UIKit

/// Centralized tactile feedback helper matching iOS audiophile remote interactions.
@MainActor
public enum HapticsManager {
    private static let lightGenerator = UIImpactFeedbackGenerator(style: .light)
    private static let mediumGenerator = UIImpactFeedbackGenerator(style: .medium)
    private static let selectionGenerator = UISelectionFeedbackGenerator()
    private static let notificationGenerator = UINotificationFeedbackGenerator()

    public static func tap() {
        lightGenerator.impactOccurred(intensity: 0.7)
    }

    public static func transportAction() {
        mediumGenerator.impactOccurred(intensity: 0.85)
    }

    public static func selection() {
        selectionGenerator.selectionChanged()
    }

    public static func success() {
        notificationGenerator.notificationOccurred(.success)
    }

    public static func warning() {
        notificationGenerator.notificationOccurred(.warning)
    }
}
