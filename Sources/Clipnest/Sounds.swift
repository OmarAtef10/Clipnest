import AppKit

final class Sounds {
    private let settings: Settings
    private var loaded: [PasteSound: NSSound] = [:]
    init(settings: Settings) {
        self.settings = settings
        for s in [PasteSound.soft, .wood] {
            loaded[s] = Bundle.main.url(forResource: s.rawValue, withExtension: "wav").flatMap { NSSound(contentsOf: $0, byReference: false) }
        }
    }
    func pasted() { play(settings.sound); tap() }
    func play(_ sound: PasteSound) {
        guard let s = loaded[sound] else { return }
        s.stop()
        s.volume = 0.6
        s.play()
    }
    func tap() { if settings.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) } }
}
