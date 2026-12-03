import CoreGraphics

/// One widget on the canvas, as the resize bands see it: its drawn frame
/// and how high it is stacked.
public struct CanvasResizeCard: Equatable, Sendable {
    public let id: String
    public let rect: CGRect
    public let z: Int

    public init(id: String, rect: CGRect, z: Int) {
        self.id = id
        self.rect = rect
        self.z = z
    }
}

/// The band around each widget that resizes it. Most of the band lies
/// outside the card, in the space between widgets, so it is easy to catch
/// and takes little of the content. The top edge has no band of its own:
/// it moves the card; the two top corners resize.
public enum CanvasResizeZones {
    public static let outside: CGFloat = 7
    public static let inside: CGFloat = 5
    public static let corner: CGFloat = 18

    /// The widget and edges a press at `point` holds, or nil where a press
    /// belongs to something else. A widget stacked higher hides the bands
    /// of the ones under it.
    public static func target(
        at point: CGPoint, cards: [CanvasResizeCard],
        outside: CGFloat = outside, inside: CGFloat = inside, corner: CGFloat = corner
    ) -> (id: String, edges: CanvasEdges)? {
        for card in cards.sorted(by: { $0.z > $1.z }) {
            let outer = card.rect.insetBy(dx: -outside, dy: -outside)
            guard outer.contains(point) else { continue }
            let inner = card.rect.insetBy(dx: inside, dy: inside)
            // The inside of a card belongs to the card, whatever lies under it.
            if inner.contains(point) { return nil }
            var edges: CanvasEdges = []
            let nearLeft = point.x < card.rect.minX + inside, nearRight = point.x > card.rect.maxX - inside
            let nearTop = point.y < card.rect.minY + inside, nearBottom = point.y > card.rect.maxY - inside
            let reach = min(corner, card.rect.width / 3, card.rect.height / 3)
            if nearLeft || (point.x < card.rect.minX + reach && (nearTop || nearBottom)) { edges.insert(.left) }
            if nearRight || (point.x > card.rect.maxX - reach && (nearTop || nearBottom)) { edges.insert(.right) }
            if nearBottom || (point.y > card.rect.maxY - reach && (nearLeft || nearRight)) { edges.insert(.bottom) }
            if nearTop || (point.y < card.rect.minY + reach && (nearLeft || nearRight)) { edges.insert(.top) }
            if edges.isSuperset(of: [.left, .right]) { edges.remove(point.x < card.rect.midX ? .right : .left) }
            if edges.isSuperset(of: [.top, .bottom]) { edges.remove(point.y < card.rect.midY ? .bottom : .top) }
            // The top edge alone moves the card.
            if edges == [.top] || edges.isEmpty { return nil }
            return (card.id, edges)
        }
        return nil
    }
}
