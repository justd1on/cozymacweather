import AVFoundation

/// The theme's sounds: short effects for what happens on the desktop, and carols softly in the background.
/// Effects come from the Essential Sound Effects Bundle (licensed for use in apps); the carols and the sleigh bells
/// are traditional melodies played by `scripts/make_music.py`.
@MainActor
enum Sound {
    enum Effect: String {
        case land, snowCrunch = "snow_crunch", dizzy, grunt, whoosh, chimney, doorOpen = "door_open", doorClose = "door_close"
        case iceCrack = "ice_crack", iceShatter = "ice_shatter", drip, frost, sparkle, pop, swoosh, unlock
        case sleighBells = "sleigh_bells"
        case fireworkLaunch = "firework_launch", fireworkBoom = "firework_boom", fireworkBoomBig = "firework_boom_big"
        case fireworkCrackle = "firework_crackle", corkPop = "cork_pop", balloonPop = "balloon_pop", partyHorn = "party_horn"
        case glassClink = "glass_clink"
        case firecracker, whistle, fountain
        case mumbleMan = "mumble_man", mumbleWoman = "mumble_woman"
        case thunder, splash, croak, squeak, buzz, scrub
        case eggFound = "egg_found", cheep, boing, baa, eggCrack = "egg_crack"
        case harp, twang, kiss, thunk, paper
        case batSqueak = "bat_squeak", boo, cackle, hoot, meow, bubble, creak
        case coin, fiddle
        case gull, click

        /// Effects recorded a few times over (`<name>_0`, `_1`…): one of them, at random.
        var variants: Int { switch self { case .mumbleMan, .mumbleWoman, .thunder: 3; default: 1 } }
        func file(_ k: Int) -> String { variants > 1 ? "\(rawValue)_\(k % variants)" : rawValue }
    }

    private static var players: [Effect: [AVAudioPlayer]] = [:]
    private static var lastPlayed: [Effect: CFTimeInterval] = [:]

    /// Plays an effect (several of the same can overlap; a burst of the same one is thinned out).
    static func play(_ effect: Effect, volume: Float = 1, minGap: CFTimeInterval = 0.06) {
        let s = WeatherSettings.shared
        guard s.soundEffects, !s.isPaused, !s.isSystemPaused else { return }
        let now = CACurrentMediaTime()
        if let last = lastPlayed[effect], now - last < minGap { return }
        lastPlayed[effect] = now
        #if DEBUG // dev aid: `--log-sound` writes what would play instead of playing it
        if CommandLine.arguments.contains("--log-sound") {
            let name = effect.file(0)
            let ok = AppResource.url("Sounds/\(name).m4a").flatMap { try? AVAudioPlayer(contentsOf: $0) } != nil
            FileHandle.standardError.write("sound \(effect.rawValue) vol=\(volume) loads=\(ok)\n".data(using: .utf8)!)
            return
        }
        #endif
        var pool = players[effect] ?? []
        let player = pool.first { !$0.isPlaying && !$0.isPlayingSoon } ?? {
            let file = effect.file(Int.random(in: 0...9))
        guard pool.count < 4, let url = AppResource.url("Sounds/\(file).m4a"),
                  let p = try? AVAudioPlayer(contentsOf: url) else { return nil }
            p.prepareToPlay()
            pool.append(p)
            return p
        }()
        players[effect] = pool
        guard let player else { return }
        let level = min(volume, 1) * Float(s.soundVolume)
        // Started off the main thread: starting a player can take ~10 ms, which would cost the frame it plays in.
        player.isPlayingSoon = true
        let box = PlayerBox(player)
        audio.async {
            box.player.volume = level
            box.player.currentTime = 0
            box.player.play()
            DispatchQueue.main.async { box.player.isPlayingSoon = false }
        }
    }

    private static let audio = DispatchQueue(label: "cozymacweather.sound", qos: .userInteractive)

    /// Loads effects ahead of time, one every few tenths of a second while nothing happens: making a player costs
    /// tens of milliseconds the first time, which would stall the very frame Santa lands in the snow.
    static func preload(_ effects: [Effect]) {
        for (k, effect) in effects.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25 * Double(k)) {
                guard players[effect]?.isEmpty ?? true, let url = AppResource.url("Sounds/\(effect.file(0)).m4a"),
                      let p = try? AVAudioPlayer(contentsOf: url) else { return }
                p.prepareToPlay()
                players[effect] = [p]
            }
        }
    }

    // MARK: Carols

    private static var playing: Theme? // whose music is on
    private static var music: AVAudioPlayer?
    private static var next = 0
    private static var delegate = MusicDelegate()
    private static var gap: DispatchWorkItem?

    /// Keeps the theme's music playing while it's on, not paused and music is wanted (called on changes).
    static func updateMusic() {
        let s = WeatherSettings.shared
        let theme = s.effectiveTheme
        if let current = music, playing != theme { // another theme: its own tunes, from the first
            current.stop(); music = nil; gap?.cancel(); gap = nil; next = 0
        }
        playing = theme
        let wanted = s.music && !(theme?.playlist.isEmpty ?? true) && !s.isPaused && !s.isSystemPaused
        if !wanted {
            gap?.cancel(); gap = nil
            if let music, music.isPlaying { fade(music, to: 0, stop: true) }
            return
        }
        if let music {
            music.volume = Float(s.soundVolume) * 0.35
            if !music.isPlaying, gap == nil { music.play() }
            return
        }
        playNext()
    }

    fileprivate static func playNext() {
        gap = nil
        let list = playing?.playlist ?? []
        guard !list.isEmpty else { return }
        let name = list[next % list.count]
        next += 1
        guard let url = AppResource.url("Sounds/\(name).m4a"), let p = try? AVAudioPlayer(contentsOf: url) else { return }
        #if DEBUG
        if CommandLine.arguments.contains("--log-sound") {
            FileHandle.standardError.write("music \(name) \(String(format: "%.1f", p.duration))s\n".data(using: .utf8)!)
            return
        }
        #endif
        p.delegate = delegate
        p.volume = 0
        music = p
        p.play()
        fade(p, to: Float(WeatherSettings.shared.soundVolume) * 0.35, stop: false)
    }

    /// A quiet pause between carols.
    fileprivate static func finished() {
        music = nil
        let work = DispatchWorkItem { MainActor.assumeIsolated { updateMusicAfterGap() } }
        gap = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: work)
    }

    private static func updateMusicAfterGap() {
        gap = nil
        updateMusic()
    }

    private static func fade(_ p: AVAudioPlayer, to volume: Float, stop: Bool) {
        p.setVolume(volume, fadeDuration: 1.2)
        if stop {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) {
                MainActor.assumeIsolated { if p.volume == 0 || !WeatherSettings.shared.music { p.pause() } }
            }
        }
    }
}

private final class MusicDelegate: NSObject, AVAudioPlayerDelegate {
    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        DispatchQueue.main.async { MainActor.assumeIsolated { Sound.finished() } }
    }
}

import SwiftUI

/// Sound switches, shared by the Dashboard's settings and Theme Studio.
struct SoundControls: View {
    @Bindable private var settings = WeatherSettings.shared

    var body: some View {
        Toggle("Sound effects", isOn: $settings.soundEffects)
        Toggle("Music", isOn: $settings.music)
        HStack {
            Image(systemName: "speaker.fill").foregroundStyle(.secondary)
            Slider(value: $settings.soundVolume, in: 0...1)
            Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary)
        }
        .disabled(!settings.soundEffects && !settings.music)
    }
}


/// Hands a player to the sound queue (AVAudioPlayer can be started from any thread).
private final class PlayerBox: @unchecked Sendable {
    let player: AVAudioPlayer
    init(_ player: AVAudioPlayer) { self.player = player }
}

private nonisolated(unsafe) var playingSoonKey: UInt8 = 0

extension AVAudioPlayer {
    /// Handed to the sound queue but maybe not playing yet: not free for another sound.
    var isPlayingSoon: Bool {
        get { (objc_getAssociatedObject(self, &playingSoonKey) as? Bool) ?? false }
        set { objc_setAssociatedObject(self, &playingSoonKey, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }
}
