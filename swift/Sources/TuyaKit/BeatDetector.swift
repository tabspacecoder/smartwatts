import Foundation

/// Finds beats in a mono audio stream as it arrives: sudden rises in loudness, bass counted
/// most, measured against how lively the last couple of seconds were. It works on ratios
/// (log energy), so the volume doesn't matter.
public struct BeatDetector: Sendable {
    /// Smallest gap between beats: keeps the light under the 3-flashes-a-second
    /// photosensitivity limit. Faster tracks land on every other beat.
    public static let minGap = 0.34

    private let hopLength: Int
    private let hopSeconds: Double
    private let lowPass: Float
    private var low1: Float = 0, low2: Float = 0
    private var bassSum: Float = 0, fullSum: Float = 0
    private var filled = 0
    private var bass1: Float = 0, bass2: Float = 0
    private var bassLevel: Float = -10, fullLevel: Float = -10
    private var history: [Float] = []
    private let historyLength: Int
    private var sinceBeat = 10.0

    public init(sampleRate: Double) {
        hopLength = max(Int(sampleRate * 0.01), 1)
        hopSeconds = Double(hopLength) / sampleRate
        lowPass = Float(1 - exp(-2 * Double.pi * 150 / sampleRate))
        historyLength = Int(2 / hopSeconds)
    }

    /// Feeds one sample; true when it completes a beat.
    public mutating func process(_ x: Float) -> Bool {
        low1 += lowPass * (x - low1)
        low2 += lowPass * (low1 - low2)
        bassSum += low2 * low2
        fullSum += x * x
        filled += 1
        guard filled == hopLength else { return false }
        defer { filled = 0; bassSum = 0; fullSum = 0 }
        return endHop(bass: bassSum / Float(hopLength), full: fullSum / Float(hopLength))
    }

    private mutating func endHop(bass: Float, full: Float) -> Bool {
        sinceBeat += hopSeconds
        // The floor sits near -80 dB, so silence and hiss never look like a rise.
        // Bass is averaged over three hops: one hop is shorter than a bass cycle and would ripple.
        let b = log10((bass + bass1 + bass2) / 3 + 1e-8), f = log10(full + 1e-8)
        (bass1, bass2) = (bass, bass1)
        let rise = max(0, b - bassLevel) + 0.5 * max(0, f - fullLevel)
        // Follow rises at once and falls slowly, so a wobbling bass note isn't a string of beats.
        bassLevel = max(b, bassLevel - 0.06)
        fullLevel = max(f, fullLevel - 0.06)

        let n = Float(max(history.count, 1))
        let mean = history.reduce(0, +) / n
        let spread = (history.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / n).squareRoot()
        history.append(rise)
        if history.count > historyLength { history.removeFirst() }

        // The first moments have nothing to compare with, so any sound would look like a beat.
        guard history.count > 20 else { return false }
        guard rise > max(0.3, mean + 1.5 * spread), sinceBeat >= Self.minGap else { return false }
        sinceBeat = 0
        return true
    }
}
