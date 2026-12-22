import Foundation

/// Phase-locked loop (PLL) time interpolator for smooth scrubber progress between
/// server `status_update` packets without jitter or visual snap-back.
public struct ScrubberClockEngine: Sendable, Equatable {
    public private(set) var anchorPosition: Double = 0
    public private(set) var anchorDate: Date = Date()
    public private(set) var duration: Double = 0
    public private(set) var isPlaying: Bool = false
    public private(set) var isScrubbing: Bool = false
    public private(set) var scrubTargetPosition: Double?

    private var seekGraceTarget: Double?
    private var seekGraceUntil: Date?

    public init() {}

    /// Synchronizes local PLL clock with authoritative server player state.
    public mutating func synchronize(
        position: Double,
        duration: Double,
        isPlaying: Bool,
        trackChanged: Bool = false,
        at now: Date = Date()
    ) {
        let clampedDuration = max(0, duration)
        let clampedPosition = max(0, min(clampedDuration > 0 ? clampedDuration : position, position))
        self.duration = clampedDuration

        let previousPosition = self.position(at: now)
        let playStateChanged = (self.isPlaying != isPlaying)
        self.isPlaying = isPlaying

        if trackChanged {
            seekGraceTarget = nil
            seekGraceUntil = nil
        }

        if isScrubbing {
            if playStateChanged {
                self.anchorPosition = previousPosition
                self.anchorDate = now
            }
            return
        }

        if let graceUntil = seekGraceUntil, let graceTarget = seekGraceTarget {
            if now < graceUntil {
                if abs(clampedPosition - graceTarget) <= 1.5 {
                    seekGraceTarget = nil
                    seekGraceUntil = nil
                } else {
                    if playStateChanged {
                        self.anchorPosition = previousPosition
                        self.anchorDate = now
                    }
                    return
                }
            } else {
                seekGraceTarget = nil
                seekGraceUntil = nil
            }
        }

        let drift = abs(previousPosition - clampedPosition)

        if trackChanged || playStateChanged || drift >= 0.85 || clampedPosition < 1.0 {
            self.anchorPosition = clampedPosition
            self.anchorDate = now
        }
    }

    public mutating func beginScrubbing(at position: Double? = nil, now: Date = Date()) {
        isScrubbing = true
        scrubTargetPosition = position ?? self.position(at: now)
    }

    public mutating func updateScrubbing(to position: Double) {
        let upper = duration > 0 ? duration : position
        scrubTargetPosition = max(0, min(upper, position))
    }

    public mutating func commitScrubbing(at finalPosition: Double, now: Date = Date()) {
        let upper = duration > 0 ? duration : finalPosition
        let clamped = max(0, min(upper, finalPosition))
        isScrubbing = false
        scrubTargetPosition = nil
        anchorPosition = clamped
        anchorDate = now
        seekGraceTarget = clamped
        seekGraceUntil = now.addingTimeInterval(3.5)
    }

    public mutating func cancelScrubbing() {
        isScrubbing = false
        scrubTargetPosition = nil
    }

    public mutating func reset(at now: Date = Date()) {
        anchorPosition = 0
        anchorDate = now
        duration = 0
        isPlaying = false
        isScrubbing = false
        scrubTargetPosition = nil
        seekGraceTarget = nil
        seekGraceUntil = nil
    }

    /// Computes instantaneous track position in seconds for the given wall-clock instant.
    public func position(at now: Date = Date()) -> Double {
        if isScrubbing, let scrubTargetPosition {
            return scrubTargetPosition
        }
        let raw: Double
        if isPlaying {
            raw = anchorPosition + max(0, now.timeIntervalSince(anchorDate))
        } else {
            raw = anchorPosition
        }
        if duration > 0 {
            return max(0, min(duration, raw))
        }
        return max(0, raw)
    }
}
