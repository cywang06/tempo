import Foundation

struct TodoItem: Identifiable, Equatable, Codable {
    let id: String
    var title: String
    var isCompleted = false
    // Changes only when completion changes; metadata edits do not invalidate a checkbox action.
    var completionToken: String? = nil
    var completedAt: Date? = nil
    var category: Category = .personal
    var deadline: Date? = nil
    var hasDeadlineTime = false
    var plannedMinutes: Double? = nil
    var notes = ""
    var location = ""
    var urgency = 0.5
    var importance = 0.5
}

enum TodoScope: String, CaseIterable { case today = "Today", week = "Week", range = "Range" }

enum TodoSort: String, CaseIterable { case priority = "Priority", deadline = "Deadline" }
enum TodoSelectionSource { case list, landscape }
enum TodoInspectorMode: Equatable { case details, scheduling(minutes: Double) }

extension TodoItem {
    // Importance carries slightly more weight; neither dimension is inferred from deadlines.
    var attention: Double { 0.45 * urgency + 0.55 * importance }
    var attentionDescription: String {
        switch attention {
        case ..<0.35: return "Room to breathe"
        case ..<0.6: return "Worth attention"
        case ..<0.8: return "Elevated attention"
        default: return "In the foreground"
        }
    }
}

// Pure geometry: opening an inspector never changes the workspace's layout proposal.
enum InspectorPlacement {
    static func frame(anchor: CGRect, workspace: CGSize, width: CGFloat, height: CGFloat) -> CGRect {
        let gap: CGFloat = 12, margin: CGFloat = 12
        let right = anchor.maxX + gap
        let x = right + width <= workspace.width - margin ? right : anchor.minX - gap - width
        return CGRect(x: min(max(margin, x), max(margin, workspace.width - width - margin)),
                      y: min(max(margin, anchor.midY - 90), max(margin, workspace.height - height - margin)),
                      width: width, height: height)
    }
}



/// Pure pointer-to-priority mapping shared by transient rendering and the drop commit.
struct PriorityDragPosition {
    let urgency: Double
    let importance: Double

    init(origin: CGPoint, translation: CGSize, size: CGSize) {
        urgency = min(1, max(0, origin.x + translation.width / max(1, size.width)))
        importance = min(1, max(0, origin.y - translation.height / max(1, size.height)))
    }
}
