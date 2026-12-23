import AppKit
import CoreGraphics
import TuyaKit

typealias RGB = (Double, Double, Double)

/// Perceptual-ish distance in 0..255 space (reference colour.py uses Oklab ramp;
/// this is the same "skip if barely moved" idea tuned for the bulb's quantised PSD).
@inline(__always) func rgbDistance(_ a: RGB, _ b: RGB) -> Double {
    let dr = abs(a.0 - b.0), dg = abs(a.1 - b.1), db = abs(a.2 - b.2)
    return max(dr, dg, db) * 0.6 + (dr + dg + db) * 0.15
}

/// Screen sync frame source: captures the chosen display at the sync rate, produces
/// a thumbnail + the three extraction results, and hands everything to the controller
/// (which owns smoothing, thresholding, black handling and the bulb send).
///
/// Capture uses CGDisplayCreateImage at 5 fps - macOS replacement for the repo's dxcam/mss.
/// No full-resolution buffers retained; the downsampled sample replaces the stride idea.
final class ScreenSyncEngine: @unchecked Sendable {
    struct Frame {
        let thumbnail: NSImage
        let sample: [UInt8]                 // 48x48 BGRA - controller extracts only the chosen mode
        let meanBrightness: Double
    }

    var onFrame: ((Frame) -> Void)?
    var onStalled: (() -> Void)?          // permission not actually active: captures keep failing

    private let queue = DispatchQueue(label: "lightctl.screensync", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var pausedForSleep = false
    private var sleepObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?
    private var stalledFrames = 0
    private(set) var displayID: CGDirectDisplayID?
    private(set) var running = false

    private static let fastFPS: Double = 5
    private static let idleFPS: Double = 2
    private var currentFPS: Double = fastFPS
    private var lastActivityAt = Date()
    private let sampleSide: Int = 48

    func preflightPermission() -> Bool { CGPreflightScreenCaptureAccess() }
    func requestPermission() { CGRequestScreenCaptureAccess() }

    func start(displayID: CGDirectDisplayID?) {
        guard !running else { setDisplay(displayID); return }
        self.displayID = displayID ?? CGMainDisplayID()
        stalledFrames = 0
        running = true

        currentFPS = Self.fastFPS
        lastActivityAt = Date()
        scheduleTimer()
        installLifecycleObservers()
    }

    /// Controller calls this whenever a frame actually moved the bulb colour; that's the
    /// signal to run captures fast again. Static screens decay to $idleFPS fps (CPU/battery).
    func markActivity() {
        lastActivityAt = Date()
    }

    private func scheduleTimer() {
        timer?.cancel()
        let src = DispatchSource.makeTimerSource(queue: queue)
        src.schedule(deadline: .now() + .milliseconds(Int(1000 / currentFPS)),
                     repeating: max(0.05, 1.0 / currentFPS), leeway: .milliseconds(10))
        src.setEventHandler { [weak self] in self?.tick() }
        src.resume()
        timer = src
    }

    private func decayIfIdle() {
        guard running, !pausedForSleep else { return }
        let target: Double = (Date().timeIntervalSince(lastActivityAt) < 1.5) ? Self.fastFPS : Self.idleFPS
        if abs(target - currentFPS) > 0.1 {
            currentFPS = target
            scheduleTimer()
        }
    }
    private func installLifecycleObservers() {
        let ws = NSWorkspace.shared.notificationCenter
        sleepObserver = ws.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.pausedForSleep = true
            self?.timer?.suspend()
        }
        wakeObserver = ws.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.pausedForSleep = false
            if self?.timer != nil { self?.timer?.resume() }
        }
        screensSleepObserver = ws.addObserver(
            forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.pausedForSleep = true
            self?.timer?.suspend()
        }
        screensWakeObserver = ws.addObserver(
            forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.pausedForSleep = false
            if self?.timer != nil { self?.timer?.resume() }
        }
    }

    private var screensSleepObserver: NSObjectProtocol?
    private var screensWakeObserver: NSObjectProtocol?

    func stop() {
        timer?.cancel()
        timer = nil
        running = false
        if let so = sleepObserver { NSWorkspace.shared.notificationCenter.removeObserver(so); sleepObserver = nil }
        if let wo = wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wo); wakeObserver = nil }
        if let so = screensSleepObserver { NSWorkspace.shared.notificationCenter.removeObserver(so); screensSleepObserver = nil }
        if let swo = screensWakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(swo); screensWakeObserver = nil }
    }

    func setDisplay(_ id: CGDirectDisplayID?) {
        displayID = id ?? CGMainDisplayID()
    }

    private func tick() {
        guard running, !pausedForSleep else { return }
        let display = displayID ?? CGMainDisplayID()
        guard let full = CGDisplayCreateImage(display) else {
            stalledFrames += 1
            if stalledFrames == 10 {
                DispatchQueue.main.async { [weak self] in self?.onStalled?() }
            }
            return
        }
        stalledFrames = 0

        let thumb = thumbnail(from: full)
        guard let buf = sampleBuffer(from: full) else { return }

        let frame = Frame(
            thumbnail: thumb,
            sample: buf,
            meanBrightness: Self.meanBrightness(buf))
        decayIfIdle()
        DispatchQueue.main.async { [weak self] in
            self?.onFrame?(frame)
        }
    }

    private func thumbnail(from image: CGImage) -> NSImage {
        let source = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
        let size = NSSize(width: 150, height: 94)
        let img = NSImage(size: size)
        img.lockFocus()
        source.draw(in: NSRect(origin: .zero, size: size),
                    from: CGRect(origin: .zero, size: NSSize(width: image.width, height: image.height)),
                    operation: .copy, fraction: 1.0)
        img.unlockFocus()
        return img
    }

    private func sampleBuffer(from image: CGImage) -> [UInt8]? {
        let side = sampleSide
        var buffer = [UInt8](repeating: 0, count: side * side * 4)
        guard let ctx = CGContext(data: &buffer, width: side, height: side,
                                  bitsPerComponent: 8, bytesPerRow: side * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.interpolationQuality = .low
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        return buffer
    }

    // MARK: - the three extraction algorithms (reference extract.py)

    static func extractDominant(_ pixels: [UInt8]) -> RGB {
        var buckets = [(r: Double, g: Double, b: Double, w: Double)](repeating: (0, 0, 0, 0), count: 36)
        var mean = RGB(0, 0, 0)
        var meanCount = 0
        var totalWeight = 0.0

        for i in stride(from: 0, to: pixels.count, by: 4) {
            let r = Double(pixels[i]), g = Double(pixels[i + 1]), b = Double(pixels[i + 2])
            let mx = max(r, g, b), mn = min(r, g, b)
            let value = mx / 255
            if value < 0.06 { continue }
            meanCount += 1
            mean = (mean.0 + r, mean.1 + g, mean.2 + b)
            let sat = mx > 0 ? (mx - mn) / mx : 0
            let weight = value * pow(sat, 1.5)
            if weight <= 0.02 { continue }
            var h = 0.0
            if mx > mn {
                let delta = mx - mn
                if mx == r { h = 60 * fmod((g - b) / delta, 6) }
                else if mx == g { h = 60 * ((b - r) / delta + 2) }
                else { h = 60 * ((r - g) / delta + 4) }
                if h < 0 { h += 360 }
            }
            let bin = min(35, Int(h / 10))
            buckets[bin].0 += r * weight; buckets[bin].1 += g * weight
            buckets[bin].2 += b * weight; buckets[bin].3 += weight
            totalWeight += weight
        }
        guard meanCount > 0 else { return (255, 255, 255) }
        let meanRGB = (mean.0 / Double(meanCount), mean.1 / Double(meanCount), mean.2 / Double(meanCount))
        if totalWeight < Double(meanCount) * 0.02 { return extractBoosted(meanRGB) }
        let best = buckets.indices.max(by: { buckets[$0].3 < buckets[$1].3 })!
        guard buckets[best].3 > 0 else { return extractBoosted(meanRGB) }
        var dom = (buckets[best].0 / buckets[best].3, buckets[best].1 / buckets[best].3, buckets[best].2 / buckets[best].3)
        let meanMax = max(meanRGB.0, meanRGB.1, meanRGB.2)
        let domMax = max(dom.0, dom.1, dom.2)
        if domMax > 0 {
            let scale = min(1.0, max(0.35, meanMax / domMax))
            dom = (dom.0 * scale, dom.1 * scale, dom.2 * scale)
        }
        return dom
    }

    static func extractAverage(_ pixels: [UInt8]) -> RGB {
        var r = 0.0, g = 0.0, b = 0.0, n = 0.0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            r += Double(pixels[i]); g += Double(pixels[i + 1]); b += Double(pixels[i + 2])
            n += 1
        }
        guard n > 0 else { return (255, 255, 255) }
        return (r / n, g / n, b / n)
    }

    static func extractBoosted(_ mean: RGB) -> RGB {
        let mx = max(mean.0, mean.1, mean.2)
        guard mx > 0 else { return (255, 255, 255) }
        let gain = 255.0 / mx
        return (
            min(255, gain * mean.0 * 0.9 + 20),
            min(255, gain * mean.1 * 0.9 + 20),
            min(255, gain * mean.2 * 0.9 + 20))
    }

    static func meanBrightness(_ buf: [UInt8]) -> Double {
        guard !buf.isEmpty else { return 0 }
        var sum = 0.0, n = 0.0
        for i in stride(from: 0, to: buf.count, by: 4) {
            sum += Double(max(buf[i], buf[i + 1], buf[i + 2]))
            n += 1
        }
        return n > 0 ? sum / (n * 255) : 0
    }
}
