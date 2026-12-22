import AVFoundation
import AppKit

final class Sounds {
    private let settings: Settings
    private var players: [PasteSound: AVAudioPlayer] = [:]
    /// Starting the speakers can take a tenth of a second, so all of it happens away from the windows.
    private let queue = DispatchQueue(label: "sounds", qos: .userInteractive)
    private(set) var played = 0

    init(settings: Settings) {
        self.settings = settings
        queue.async {
            for sound in PasteSound.allCases {
                self.players[sound] = Bundle.main.url(forResource: sound.rawValue, withExtension: "wav").flatMap { try? AVAudioPlayer(contentsOf: $0) }
            }
        }
    }

    func pasted() { if settings.playsSound { play(settings.sound) }; tap() }

    func play(_ sound: PasteSound) { played += 1; start(sound, volume: 1) }

    /// Speakers and displays fall asleep and swallow the first moments of a sound. This wakes them, silently, while the panel opens.
    func prepare() { if settings.playsSound { start(settings.sound, volume: 0) } }

    private func start(_ sound: PasteSound, volume: Float) {
        queue.async {
            guard let player = self.players[sound] else { return }
            player.volume = volume
            player.currentTime = 0
            player.play()
        }
    }

    func tap() { if settings.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) } }
}
