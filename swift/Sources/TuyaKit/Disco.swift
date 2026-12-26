import Foundation

/// Disco: hard jumps between vivid colours, on a 120 BPM beat.
public struct Disco: Sendable {
    /// Two changes a second at constant brightness: stays under the 3-flashes-a-second
    /// photosensitivity limit, and well under the rate that floods the bulb.
    public static let beat: Duration = .milliseconds(500)

    private var hue = Int.random(in: 0..<360)

    public init() {}

    /// Next colour, always at least 80 degrees round the wheel so every beat is a visible change.
    public mutating func next(brightness: Int) -> HSV {
        hue = (hue + Int.random(in: 80...280)) % 360
        return HSV(h: hue, s: 1000, v: brightness)
    }
}
