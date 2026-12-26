import Foundation
import XCTest
@testable import TuyaKit

final class BeatDetectorTests: XCTestCase {
    private let sampleRate = 48_000.0

    /// A kick drum on every beat over a held chord.
    private func track(bpm: Double, seconds: Double = 12, gain: Double = 1, kick: Double = 0.8) -> [Float] {
        let period = 60 / bpm
        return (0..<Int(seconds * sampleRate)).map { i in
            let t = Double(i) / sampleRate
            let sinceKick = t.truncatingRemainder(dividingBy: period)
            let drum = kick * exp(-sinceKick * 18) * sin(2 * .pi * 50 * sinceKick)
            let chord = 0.05 * (sin(2 * .pi * 220 * t) + sin(2 * .pi * 277 * t) + sin(2 * .pi * 330 * t))
            return Float((drum + chord) * gain)
        }
    }

    /// Beat times, once the detector has had two seconds to settle.
    private func beats(in samples: [Float]) -> [Double] {
        var detector = BeatDetector(sampleRate: sampleRate)
        var times: [Double] = []
        for (i, sample) in samples.enumerated() where detector.process(sample) {
            times.append(Double(i) / sampleRate)
        }
        return times.filter { $0 > 2 }
    }

    private func assertFollows(bpm: Double, gain: Double = 1) {
        let period = 60 / bpm
        let found = beats(in: track(bpm: bpm, gain: gain))
        XCTAssertEqual(Double(found.count), 10 / period, accuracy: 1.5, "\(bpm) BPM")
        for time in found {
            let offset = time.truncatingRemainder(dividingBy: period)
            XCTAssertLessThan(min(offset, period - offset), 0.05, "\(bpm) BPM, beat at \(time)")
        }
    }

    func testFollowsCommonTempos() {
        for bpm in [75.0, 100, 120, 140, 174] { assertFollows(bpm: bpm) }
    }

    func testVolumeDoesNotMatter() {
        assertFollows(bpm: 120, gain: 0.02)
    }

    func testNoBeatsWithoutADrum() {
        XCTAssertEqual(beats(in: [Float](repeating: 0, count: 480_000)).count, 0)
        XCTAssertEqual(beats(in: track(bpm: 120, kick: 0)).count, 0)
    }

    func testStartingMidSongIsNotABeat() {
        var detector = BeatDetector(sampleRate: sampleRate)
        let chord = track(bpm: 120, seconds: 3, kick: 0)
        XCTAssertFalse(chord.reduce(false) { detector.process($1) || $0 })
    }

    func testNeverFasterThanTheFlashLimit() {
        let found = beats(in: track(bpm: 240))
        XCTAssertFalse(found.isEmpty)
        for (a, b) in zip(found, found.dropFirst()) {
            XCTAssertGreaterThanOrEqual(b - a, BeatDetector.minGap - 0.011)
        }
        XCTAssertLessThan(1 / BeatDetector.minGap, 3)
    }

    func testDiscoAlwaysJumpsToAClearlyDifferentColour() {
        var disco = Disco()
        var last = disco.next(brightness: 1000).h
        for _ in 0..<500 {
            let colour = disco.next(brightness: 1000)
            let distance = abs(colour.h - last)
            XCTAssertGreaterThanOrEqual(min(distance, 360 - distance), 80)
            XCTAssertEqual(colour.s, 1000)
            last = colour.h
        }
    }
}
