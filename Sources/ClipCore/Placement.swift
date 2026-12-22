import Foundation

/// Where windows go. Pure arithmetic in screen coordinates, where y grows upwards.
public enum Placement {
    public static let edge = 8.0

    /// Next to the pointer and always fully on screen. `anchor` is the pointer's place in the panel (0...1, y down), where it grows from.
    public static func panel(size: CGSize, pointer: CGPoint, visible: CGRect) -> (origin: CGPoint, anchor: CGPoint) {
        let x = max(visible.minX + edge, min(pointer.x + 6, visible.maxX - size.width - edge))
        let y = max(visible.minY + edge, min(pointer.y - size.height - 6, visible.maxY - size.height - edge))
        func unit(_ v: Double) -> Double { max(0, min(1, v)) }
        return (CGPoint(x: x, y: y), CGPoint(x: unit((pointer.x - x) / size.width), y: unit(1 - (pointer.y - y) / size.height)))
    }

    /// Beside the panel: right if there is room, otherwise left, with the tops lined up.
    public static func preview(size: CGSize, beside panel: CGRect, visible: CGRect) -> (origin: CGPoint, isRight: Bool) {
        let isRight = panel.maxX + 10 + size.width <= visible.maxX - edge || panel.minX - 10 - size.width < visible.minX + edge
        let x = isRight ? min(panel.maxX + 10, visible.maxX - size.width - edge) : panel.minX - 10 - size.width
        let y = max(visible.minY + edge, min(panel.maxY - size.height, visible.maxY - size.height - edge))
        return (CGPoint(x: x, y: y), isRight)
    }
}
