import AVFoundation

/// A loop ready to play. Nothing writes to the buffer once it is made, so it can cross threads.
struct LoadedLoop: @unchecked Sendable {
    let buffer: AVAudioPCMBuffer
}

/// Where a built-in sound comes from: a field recording if one is bundled, otherwise `Synth`.
public enum SoundLibrary {
    /// Seconds over which a recording's end is blended into its start.
    static let seam = 4.0

    public static func url(for id: String) -> URL? {
        Catalog.resources.url(forResource: id, withExtension: "m4a", subdirectory: "Sounds")
    }

    /// Two channels of samples whose end flows into their start.
    public static func loop(for id: String) -> [[Float]] {
        url(for: id).flatMap { recording($0, loudness: Synth.loudness(id)) } ?? Synth.loop(for: id)
    }

    /// The same loop, ready to play.
    static func loaded(_ id: String) -> LoadedLoop? {
        (try? AudioEngine.buffer(from: loop(for: id))).map(LoadedLoop.init)
    }

    private static func recording(_ url: URL, loudness target: Float) -> [[Float]]? {
        guard let file = try? AVAudioFile(forReading: url), file.processingFormat.sampleRate == Synth.sampleRate,
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: buffer)) != nil, let data = buffer.floatChannelData else { return nil }
        let length = Int(buffer.frameLength), fade = Int(seam * Synth.sampleRate)
        guard length > fade * 3 else { return nil }
        let channels = Int(file.processingFormat.channelCount)
        var out = (0..<2).map { Array(UnsafeBufferPointer(start: data[min($0, channels - 1)], count: length)) }

        // Equal-power crossfade of the tail into the head, so the repeat cannot be heard as a cut.
        let body = length - fade
        for c in 0..<2 {
            for i in 0..<fade {
                let x = Float(i) / Float(fade)
                out[c][i] = out[c][i] * sin(x * .pi / 2) + out[c][body + i] * cos(x * .pi / 2)
            }
            out[c].removeLast(fade)
        }
        level(&out, to: target)
        return out
    }

    /// Matches the loudness of the other sounds, rounding off any peaks that would clip.
    private static func level(_ channels: inout [[Float]], to target: Float) {
        var sum: Float = 0, count = 0
        for channel in channels {
            for s in channel { sum += s * s }
            count += channel.count
        }
        let rms = (sum / Float(max(count, 1))).squareRoot()
        guard rms > 0 else { return }
        let gain = target / rms, knee: Float = 0.6, ceiling: Float = 0.9
        for c in channels.indices {
            for i in channels[c].indices {
                let s = channels[c][i] * gain
                channels[c][i] = abs(s) <= knee ? s : copysign(knee + (ceiling - knee) * tanh((abs(s) - knee) / (ceiling - knee)), s)
            }
        }
    }
}
