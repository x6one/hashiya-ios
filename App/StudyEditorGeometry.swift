import Foundation

struct StudyEditorFrames {
    var document: CGRect
    var toolbar: CGRect
    static func calculate(in bounds: CGRect, toolbarHeight: CGFloat, placement: StudyToolbarPlacement) -> StudyEditorFrames {
        guard !bounds.isNull, [bounds.minX, bounds.minY, bounds.width, bounds.height].allSatisfy({ $0.isFinite }),
              bounds.width >= 0, bounds.height >= 0 else { return StudyEditorFrames(document: .zero, toolbar: .zero) }
        let height = min(bounds.height, max(0, toolbarHeight.isFinite ? toolbarHeight : 0))
        let top = placement == .top
        return StudyEditorFrames(
            document: CGRect(x: bounds.minX, y: bounds.minY + (top ? height : 0), width: bounds.width, height: bounds.height - height),
            toolbar: CGRect(x: bounds.minX, y: top ? bounds.minY : bounds.maxY - height, width: bounds.width, height: height))
    }
}
