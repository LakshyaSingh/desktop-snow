import AVFoundation

/// Plays recorded sounds in time with the animations: bangs and crackles for
/// the fireworks, bells and a laugh for Santa. All recordings are public domain
/// or CC0; see art/sounds/CREDITS.md.
@MainActor
final class Boom {
    private static let booms = (1...8).compactMap { load("boom-\($0)") }
    private static let crackles = (1...4).compactMap { load("crackle-\($0)") }
    private static let laughs = (1...4).compactMap { load("hoho-\($0)") }
    private static let bells = [load("sleighbells")].compactMap { $0 }
    private var playing: [AVAudioPlayer] = []

    private static func load(_ name: String) -> Data? {
        let folder = ProcessInfo.processInfo.environment["SNOW_ASSETS"].map { URL(fileURLWithPath: $0) } ?? Bundle.main.resourceURL
        return folder.flatMap { try? Data(contentsOf: $0.appendingPathComponent(name + ".m4a")) }
    }

    /// `at` is on the same clock as the animations; `across` is 0 at the left
    /// of the screen and 1 at the right.
    func burst(at: CFTimeInterval, across: CGFloat, size: CGFloat, crackles: Bool) {
        playing.removeAll { !$0.isPlaying }
        // The sound arrives a moment after the light, as it does outdoors.
        play(Self.booms, at: at + 0.10, pan: across, volume: 0.30 + 0.28 * Float(size - 0.75), rate: Float(1.18 - 0.22 * size))
        if crackles { play(Self.crackles, at: at + 0.95, pan: across, volume: 0.20, rate: .random(in: 0.95...1.1)) }
    }

    /// Santa's flight, right to left. The bells are one recording as long as the
    /// flight, already moving across and swelling as he passes.
    func sleigh(from start: CFTimeInterval) {
        play(Self.bells, at: start, pan: 0.5, volume: 0.42, rate: 1)
        let first = Self.laughs.indices.shuffled().prefix(2).map { Self.laughs[$0] } // never the same laugh twice
        guard first.count == 2 else { return }
        play([first[0]], at: start + 9.2, pan: 0.68, volume: 0.75, rate: 1)
        play([first[1]], at: start + 14.6, pan: 0.2, volume: 0.32, rate: 1) // calling back as he goes
    }

    func stop() { playing.forEach { $0.stop() }; playing = [] }

    private func play(_ clips: [Data], at time: CFTimeInterval, pan: CGFloat, volume: Float, rate: Float) {
        let wait = time - CACurrentMediaTime()
        guard wait > 0, let clip = clips.randomElement(), let p = try? AVAudioPlayer(data: clip) else { return }
        (p.enableRate, p.rate, p.volume, p.pan) = (true, rate, volume, Float(pan * 2 - 1) * 0.6)
        p.prepareToPlay()
        p.play(atTime: p.deviceCurrentTime + wait)
        playing.append(p)
    }
}
