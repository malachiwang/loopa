import Foundation

/// The built-in default sound. Synthesized at first use so the repo ships zero
/// audio assets and there is nothing to license. (No, it is not "Never Gonna
/// Give You Up" — that stays a future streaming-provider joke, not shipped audio.)
enum SoundLibrary {
    static let pingLabel = "Loopa Ping"
    static let alarmLabel = "Alarm Ping"

    static var pingURL: URL {
        Persistence.directory.appendingPathComponent("loopa-ping.wav")
    }

    static var alarmURL: URL {
        Persistence.directory.appendingPathComponent("loopa-alarm.wav")
    }

    /// Returns the ping file URL, rendering it on first use.
    static func ensurePing() -> URL? {
        ensure(url: pingURL, render: renderPingWAV)
    }

    /// The Paused-state alarm: two urgent alternating tones. Annoying enough
    /// to answer the permission prompt, which is the entire point.
    static func ensureAlarm() -> URL? {
        ensure(url: alarmURL, render: renderAlarmWAV)
    }

    private static func ensure(url: URL, render: () -> Data) -> URL? {
        if FileManager.default.fileExists(atPath: url.path) { return url }
        Persistence.ensureDirectory()
        do {
            try render().write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    private static func renderAlarmWAV() -> Data {
        let sampleRate = 44_100.0
        let duration = 1.6
        let frames = Int(sampleRate * duration)
        var samples = [Float](repeating: 0, count: frames)

        // Four beeps alternating between two tones, with short decays.
        let beeps: [(start: Double, freq: Double)] = [
            (0.00, 880.0), (0.40, 660.0), (0.80, 880.0), (1.20, 660.0),
        ]
        for beep in beeps {
            let offset = Int(beep.start * sampleRate)
            let count = Int(0.28 * sampleRate)
            for i in 0..<count where offset + i < frames {
                let t = Double(i) / sampleRate
                let attack = min(1.0, t / 0.005)
                let decay = exp(-t * 9.0)
                let wave = sin(2 * .pi * beep.freq * t) + 0.25 * sin(6 * .pi * beep.freq * t)
                samples[offset + i] += Float(0.42 * attack * decay * wave)
            }
        }
        return wavContainer(samples: samples, sampleRate: sampleRate)
    }

    /// A short original three-note "victory ping" (E5 → A5 → E6) with a soft
    /// decay and a little silence so looping it isn't punishment.
    private static func renderPingWAV() -> Data {
        let sampleRate = 44_100.0
        let duration = 2.2
        let frames = Int(sampleRate * duration)
        var samples = [Float](repeating: 0, count: frames)

        let notes: [(start: Double, freq: Double, length: Double, gain: Double)] = [
            (0.00, 659.25, 0.60, 0.40),
            (0.16, 880.00, 0.80, 0.40),
            (0.32, 1318.51, 1.10, 0.28),
        ]
        for note in notes {
            let offset = Int(note.start * sampleRate)
            let count = Int(note.length * sampleRate)
            for i in 0..<count where offset + i < frames {
                let t = Double(i) / sampleRate
                let attack = min(1.0, t / 0.01)
                let decay = exp(-t * 4.5)
                let wave = sin(2 * .pi * note.freq * t) + 0.35 * sin(4 * .pi * note.freq * t)
                samples[offset + i] += Float(note.gain * attack * decay * wave)
            }
        }

        return wavContainer(samples: samples, sampleRate: sampleRate)
    }

    /// Minimal 16-bit mono PCM WAV container.
    private static func wavContainer(samples: [Float], sampleRate: Double) -> Data {
        var pcm = Data(capacity: samples.count * 2)
        for sample in samples {
            let clamped = max(-1, min(1, sample))
            var value = Int16(clamped * 32_767).littleEndian
            withUnsafeBytes(of: &value) { pcm.append(contentsOf: $0) }
        }
        var wav = Data()
        func tag(_ s: String) { wav.append(contentsOf: s.utf8) }
        func u32(_ v: UInt32) { var x = v.littleEndian; withUnsafeBytes(of: &x) { wav.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { var x = v.littleEndian; withUnsafeBytes(of: &x) { wav.append(contentsOf: $0) } }
        tag("RIFF"); u32(UInt32(36 + pcm.count)); tag("WAVE")
        tag("fmt "); u32(16); u16(1); u16(1)
        u32(UInt32(sampleRate)); u32(UInt32(sampleRate) * 2); u16(2); u16(16)
        tag("data"); u32(UInt32(pcm.count))
        wav.append(pcm)
        return wav
    }
}
