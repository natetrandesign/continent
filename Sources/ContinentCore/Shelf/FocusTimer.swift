import Foundation

/// A Pomodoro-style timer: focus, then a short rest, then focus again.
public struct FocusTimer: Equatable, Sendable {
    public enum Phase: String, Equatable, Sendable {
        case focus
        case rest

        public var title: String { self == .focus ? "Focus" : "Break" }
    }

    public var focusLength: TimeInterval
    public var restLength: TimeInterval
    public private(set) var phase: Phase = .focus
    /// Set while running.
    public private(set) var endsAt: Date?
    /// Time left while paused (or not started).
    private var pausedRemaining: TimeInterval

    public init(focusLength: TimeInterval = 25 * 60, restLength: TimeInterval = 5 * 60) {
        self.focusLength = focusLength
        self.restLength = restLength
        self.pausedRemaining = focusLength
    }

    public var isRunning: Bool { endsAt != nil }

    private var phaseLength: TimeInterval { phase == .focus ? focusLength : restLength }

    public func remaining(at now: Date) -> TimeInterval {
        if let endsAt { return max(0, endsAt.timeIntervalSince(now)) }
        return pausedRemaining
    }

    /// 0 at the start of the phase, 1 at the end.
    public func progress(at now: Date) -> Double {
        guard phaseLength > 0 else { return 1 }
        return 1 - remaining(at: now) / phaseLength
    }

    public mutating func start(at now: Date) {
        guard endsAt == nil else { return }
        endsAt = now.addingTimeInterval(pausedRemaining)
    }

    public mutating func pause(at now: Date) {
        guard let endsAt else { return }
        pausedRemaining = max(0, endsAt.timeIntervalSince(now))
        self.endsAt = nil
    }

    /// Back to the start of a focus phase, stopped.
    public mutating func reset() {
        phase = .focus
        endsAt = nil
        pausedRemaining = focusLength
    }

    /// When the running phase has ended, switches to the next phase (stopped) and returns
    /// the phase that just finished. Returns nil otherwise.
    public mutating func finishIfDue(at now: Date) -> Phase? {
        guard let endsAt, endsAt <= now else { return nil }
        let finished = phase
        phase = finished == .focus ? .rest : .focus
        self.endsAt = nil
        pausedRemaining = phaseLength
        return finished
    }

    /// "24:59".
    public static func format(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded(.up))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
