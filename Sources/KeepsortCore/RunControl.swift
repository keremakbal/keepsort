import Foundation

/// Optional progress and cancellation for long operations. The defaults do nothing, so the CLI is unaffected.
/// `isCancelled` is polled only at safe points: between entries, never in the middle of a move.
public struct RunControl: Sendable {
    public var isCancelled: @Sendable () -> Bool
    /// Called with the number of items handled so far and the total when it is known (0 when unknown).
    public var progress: @Sendable (_ done: Int, _ total: Int) -> Void

    public init(isCancelled: @escaping @Sendable () -> Bool = { false },
                progress: @escaping @Sendable (Int, Int) -> Void = { _, _ in }) {
        self.isCancelled = isCancelled
        self.progress = progress
    }

    public static let none = RunControl()
}
