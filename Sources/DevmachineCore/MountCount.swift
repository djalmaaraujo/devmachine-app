/// How many views of one thing are on screen, so work shared by them starts
/// with the first and stops with the last, whatever order they come and go in.
public struct MountCount: Sendable {
    private var count = 0

    public init() {}

    public var isMounted: Bool { count > 0 }

    public mutating func enter() -> Bool {
        count += 1
        return count == 1
    }

    public mutating func leave() -> Bool {
        guard count > 0 else { return false }
        count -= 1
        return count == 0
    }
}
