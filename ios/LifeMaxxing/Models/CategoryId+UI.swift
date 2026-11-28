import SwiftUI

extension CategoryId {
    var questPrompt: String {
        switch self {
        case .fitness:
            return "Complete a workout, go for a run, or do any form of physical activity today. Even a 20-minute walk counts."
        case .screenDiscipline:
            return "Stay off social media and limit recreational screen time. Put the phone down and be present."
        case .focus:
            return "Put in deep, focused work or study time. No distractions — just you and the task at hand."
        case .personalGoals:
            // Only ever shown as empty-state copy (zero goals created yet) -
            // once a goal exists, CategoryDetailView's personalGoals branch
            // shows the real check-in list instead of this prompt card.
            return "Create your first goal to start tracking progress toward it."
        case .reflection:
            return "Take time to journal, meditate, or reflect on your day. Clarity comes from slowing down."
        case .spiritual:
            return "Engage in prayer, reading, or a spiritual practice that centers and grounds you."
        }
    }

    var color: Color {
        switch self {
        case .fitness:          return Color(hex: "F7C8A8").opacity(0.75)
        case .screenDiscipline: return Color(hex: "B4C8E0").opacity(0.75)
        case .focus:            return Color(hex: "C0B8E0").opacity(0.75)
        case .personalGoals:    return Color(hex: "B4D4A8").opacity(0.75)
        case .reflection:       return Color(hex: "E0B4C4").opacity(0.75)
        case .spiritual:        return Color(hex: "E8D4A8").opacity(0.75)
        }
    }
}
