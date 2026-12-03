import AVFoundation
import Foundation

/// Procedurally synthesized sound effects (no audio assets), played through a small pool of player nodes.
@MainActor
final class SoundEngine {
    static let shared = SoundEngine()

    enum Effect: CaseIterable {
        case cardSlide, cardFlip, select, pegTap, scoreYou, scoreComputer, go, win, lose
    }

    var isMuted: Bool {
        didSet { UserDefaults.standard.set(isMuted, forKey: "soundMuted") }
    }

    private let engine = AVAudioEngine()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
    private var players: [AVAudioPlayerNode] = []
    private var nextPlayer = 0
    private var buffers: [Effect: [AVAudioPCMBuffer]] = [:]
    private var started = false

    private init() {
        isMuted = UserDefaults.standard.bool(forKey: "soundMuted")
    }

    func play(_ effect: Effect, after delay: TimeInterval = 0, volume: Float = 1) {
        guard !isMuted else { return }
        if delay > 0.005 {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.playNow(effect, volume: volume)
            }
        } else {
            playNow(effect, volume: volume)
        }
    }

    private func playNow(_ effect: Effect, volume: Float) {
        guard !isMuted, startIfNeeded(), let variants = buffers[effect], let buffer = variants.randomElement() else { return }
        let player = players[nextPlayer]
        nextPlayer = (nextPlayer + 1) % players.count
        player.volume = volume * Float.random(in: 0.85...1.0)
        player.scheduleBuffer(buffer, at: nil, options: .interrupts)
        if !player.isPlaying { player.play() }
    }

    private func startIfNeeded() -> Bool {
        if started { return engine.isRunning }
        started = true
        for _ in 0..<14 {
            let player = AVAudioPlayerNode()
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            players.append(player)
        }
        engine.mainMixerNode.outputVolume = 0.8
        for effect in Effect.allCases { buffers[effect] = Synth.variants(for: effect, format: format) }
        do {
            try engine.start()
            return true
        } catch {
            return false
        }
    }
}

// MARK: - Synthesis

private enum Synth {
    static let rate = 44_100.0

    static func variants(for effect: SoundEngine.Effect, format: AVAudioFormat) -> [AVAudioPCMBuffer] {
        let generators: [() -> [Float]]
        switch effect {
        case .cardSlide: generators = (0..<4).map { i in { cardSlide(seed: UInt64(i + 1), brightness: 0.85 + Double(i) * 0.05) } }
        case .cardFlip: generators = (0..<3).map { i in { cardFlip(seed: UInt64(i + 10)) } }
        case .select: generators = [{ tick() }]
        case .pegTap: generators = (0..<3).map { i in { woodTap(pitch: 1.0 + Double(i) * 0.06, seed: UInt64(i + 20)) } }
        case .scoreYou: generators = [{ chime(notes: [880.0, 1318.5], spacing: 0.075, level: 0.32) }]
        case .scoreComputer: generators = [{ chime(notes: [659.3, 784.0], spacing: 0.075, level: 0.26) }]
        case .go: generators = [{ woodTap(pitch: 0.55, seed: 30) + silence(0.07) + woodTap(pitch: 0.48, seed: 31) }]
        case .win: generators = [{ chime(notes: [523.3, 659.3, 784.0, 1046.5, 1318.5], spacing: 0.12, level: 0.3, tail: 1.4) }]
        case .lose: generators = [{ chime(notes: [587.3, 523.3, 440.0, 349.2], spacing: 0.18, level: 0.25, tail: 1.2) }]
        }
        return generators.compactMap { buffer(from: $0(), format: format) }
    }

    private static func buffer(from samples: [Float], format: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)) else { return nil }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        let channel = buffer.floatChannelData![0]
        for (i, s) in samples.enumerated() { channel[i] = s }
        return buffer
    }

    private static func silence(_ seconds: Double) -> [Float] { [Float](repeating: 0, count: Int(seconds * rate)) }

    /// Card sliding across felt: dark, low-passed noise with a soft swell, landing on a low thump.
    static func cardSlide(seed: UInt64, brightness: Double) -> [Float] {
        var rng = Noise(seed: seed)
        let n = Int(0.15 * rate)
        var out = [Float](repeating: 0, count: n)
        // Two cascaded one-pole low-passes (~700–800 Hz) for a steep treble roll-off,
        // and a gentle high-pass (~70 Hz) that only removes rumble.
        let lpCoeff = 0.11 * brightness
        var lp1 = 0.0, lp2 = 0.0, hp = 0.0, prev = 0.0
        // ~150 Hz plus a harmonic so it still reads on laptop speakers; slight variety between variants.
        let thumpFreq = 145.0 + Double(seed % 4) * 6
        for i in 0..<n {
            let t = Double(i) / rate
            lp1 += (rng.next() - lp1) * lpCoeff
            lp2 += (lp1 - lp2) * lpCoeff
            hp = 0.99 * (hp + lp2 - prev)
            prev = lp2
            let swell = min(1, t / 0.03) * exp(-max(0, t - 0.035) / 0.04)
            var sample = hp * swell
            // Landing: a soft, low "thump" instead of a bright click.
            let tl = t - 0.09
            if tl > 0 {
                let tone = sin(2 * .pi * thumpFreq * tl) + 0.35 * sin(2 * .pi * 2 * thumpFreq * tl)
                sample += 0.12 * tone * exp(-tl / 0.025) * min(1, tl / 0.002)
                sample += 0.4 * lp2 * exp(-tl / 0.012)
            }
            out[i] = Float(sample)
        }
        return normalized(out, peak: 0.6)
    }

    private static func normalized(_ samples: [Float], peak: Float) -> [Float] {
        let maxAbs = samples.map(abs).max() ?? 0
        guard maxAbs > 0 else { return samples }
        let gain = peak / maxAbs
        return samples.map { $0 * gain }
    }

    /// Card snapping over: two quick papery clicks.
    static func cardFlip(seed: UInt64) -> [Float] {
        var rng = Noise(seed: seed)
        let n = Int(0.09 * rate)
        var out = [Float](repeating: 0, count: n)
        var low = 0.0
        for i in 0..<n {
            let t = Double(i) / rate
            low += (rng.next() - low) * 0.6
            let e1 = exp(-t / 0.006)
            let t2 = t - 0.045
            let e2 = t2 > 0 ? exp(-t2 / 0.008) * 0.7 : 0
            out[i] = Float(low * (e1 + e2) * 0.6)
        }
        return out
    }

    static func tick() -> [Float] {
        let n = Int(0.03 * rate)
        return (0..<n).map { i in
            let t = Double(i) / rate
            return Float(sin(2 * .pi * 2400 * t) * exp(-t / 0.005) * 0.18)
        }
    }

    /// Peg dropping into a wooden hole: inharmonic partials with a fast decay plus a transient.
    static func woodTap(pitch: Double, seed: UInt64) -> [Float] {
        var rng = Noise(seed: seed)
        let n = Int(0.12 * rate)
        let partials: [(Double, Double, Double)] = [(820, 1.0, 0.030), (1960, 0.5, 0.018), (3150, 0.25, 0.010), (240, 0.6, 0.040)]
        return (0..<n).map { i in
            let t = Double(i) / rate
            var s = 0.0
            for (f, a, tau) in partials { s += a * sin(2 * .pi * f * pitch * t) * exp(-t / tau) }
            s += rng.next() * exp(-t / 0.0025) * 0.6
            return Float(s * 0.28)
        }
    }

    /// Soft bell / marimba tones in sequence.
    static func chime(notes: [Double], spacing: Double, level: Double, tail: Double = 0.7) -> [Float] {
        let n = Int((Double(notes.count - 1) * spacing + tail) * rate)
        var out = [Float](repeating: 0, count: n)
        for (k, f) in notes.enumerated() {
            let start = Int(Double(k) * spacing * rate)
            for i in start..<n {
                let t = Double(i - start) / rate
                let env = min(1, t / 0.004) * exp(-t / (tail * 0.35))
                let s = sin(2 * .pi * f * t) + 0.35 * sin(2 * .pi * f * 2.01 * t) * exp(-t / 0.08) + 0.12 * sin(2 * .pi * f * 3.98 * t) * exp(-t / 0.04)
                out[i] += Float(s * env * level / 1.4)
            }
        }
        return out
    }

    struct Noise {
        var state: UInt64
        init(seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 | 1 }
        mutating func next() -> Double {
            state ^= state << 13; state ^= state >> 7; state ^= state << 17
            return Double(state % 2_000_001) / 1_000_000 - 1
        }
    }
}
