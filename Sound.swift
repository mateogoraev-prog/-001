import AVFoundation

/// Простые звуки, сгенерированные кодом (файлов не нужно).
final class Sound {
    static let shared = Sound()

    enum Kind { case thud, chime, creak, hum }

    private let engine = AVAudioEngine()
    private let sfx = AVAudioPlayerNode()
    private let drone = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
    private var buffers: [Kind: AVAudioPCMBuffer] = [:]
    private var started = false

    func start() {
        if started { return }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [])
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {}

        engine.attach(sfx)
        engine.attach(drone)
        engine.connect(sfx, to: engine.mainMixerNode, format: format)
        engine.connect(drone, to: engine.mainMixerNode, format: format)

        buffers[.thud] = make(0.7) { t in
            let env = exp(-6.0 * t)
            let tone = sin(2.0 * Double.pi * 70.0 * t * exp(-2.5 * t))
            let noise = Double.random(in: -1...1) * exp(-18.0 * t)
            return (tone * 0.9 + noise * 0.4) * env
        }
        buffers[.chime] = make(1.2) { t in
            let a = sin(2.0 * Double.pi * 880.0 * t) * exp(-4.0 * t)
            let b = sin(2.0 * Double.pi * 1320.0 * t) * 0.5 * exp(-5.0 * t)
            return (a + b) * 0.4
        }
        buffers[.creak] = make(1.6) { t in
            let f = 180.0 + 90.0 * sin(2.0 * Double.pi * 2.5 * t)
            let env = sin(Double.pi * min(1.0, t / 1.6))
            return sin(2.0 * Double.pi * f * t) * env * 0.25
        }
        buffers[.hum] = make(2.0) { t in
            (sin(2.0 * Double.pi * 55.0 * t) + sin(2.0 * Double.pi * 60.0 * t)) * 0.25
        }

        do { try engine.start() } catch { return }
        started = true

        drone.volume = 0.22
        if let hum = buffers[.hum] {
            drone.scheduleBuffer(hum, at: nil, options: .loops, completionHandler: nil)
            drone.play()
        }
        sfx.play()
    }

    func play(_ kind: Kind) {
        guard started, let buffer = buffers[kind] else { return }
        sfx.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
    }

    private func make(_ seconds: Double, _ f: (Double) -> Double) -> AVAudioPCMBuffer {
        let frames = AVAudioFrameCount(seconds * 44100.0)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        let p = buffer.floatChannelData![0]
        for i in 0..<Int(frames) {
            p[i] = Float(f(Double(i) / 44100.0))
        }
        return buffer
    }
}
