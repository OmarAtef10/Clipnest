import Carbon.HIToolbox
import Foundation
import Observation

enum AppInfo {
    static let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Clipnest"
    static let id = Bundle.main.bundleIdentifier ?? "local.clipnest"
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
}

enum PanelSize: String, CaseIterable {
    case small, medium, large
    var size: CGSize {
        switch self {
        case .small: CGSize(width: 340, height: 400)
        case .medium: CGSize(width: 390, height: 480)
        case .large: CGSize(width: 450, height: 580)
        }
    }
}

enum KeepHistory: String, CaseIterable {
    case day, week, month, forever
    var label: String { ["day": "1 day", "week": "1 week", "month": "1 month", "forever": "Unlimited"][rawValue]! }
    var days: Double? { ["day": 1, "week": 7, "month": 30][rawValue] }
}

enum PasteSound: String, CaseIterable { case soft, wood }

struct Shortcut: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32
    /// Tapping ⌥ twice. It is not a normal shortcut, so it also works in password fields.
    var isDoubleTap = false

    static let optionV = Shortcut(keyCode: UInt32(kVK_ANSI_V), modifiers: UInt32(optionKey))
    static let optionC = Shortcut(keyCode: UInt32(kVK_ANSI_C), modifiers: UInt32(optionKey))
    static let doubleTapOption = Shortcut(keyCode: 0, modifiers: 0, isDoubleTap: true)
}

@Observable final class Settings {
    @ObservationIgnored private let store: UserDefaults
    var opensAtTop: Bool { didSet { store.set(opensAtTop, forKey: "opensAtTop") } }
    var usesTopEdge: Bool { didSet { store.set(usesTopEdge, forKey: "usesTopEdge") } }
    var size: PanelSize { didSet { store.set(size.rawValue, forKey: "size") } }
    var extraHeight: Double { didSet { store.set(extraHeight, forKey: "extraHeight") } }
    var glass: Bool { didSet { store.set(glass, forKey: "glass") } }
    var transparency: Double { didSet { store.set(transparency, forKey: "transparency") } }
    var shortcut: Shortcut { didSet { store.set(try? JSONEncoder().encode(shortcut), forKey: "shortcut") } }
    var keep: KeepHistory { didSet { store.set(keep.rawValue, forKey: "keep") } }
    var pastesOnSelect: Bool { didSet { store.set(pastesOnSelect, forKey: "pastesOnSelect") } }
    var excluded: [String] { didSet { store.set(excluded, forKey: "excluded") } }
    var animatesPaste: Bool { didSet { store.set(animatesPaste, forKey: "animatesPaste") } }
    var playsSound: Bool { didSet { store.set(playsSound, forKey: "playsSound") } }
    var sound: PasteSound { didSet { store.set(sound.rawValue, forKey: "sound") } }
    var haptics: Bool { didSet { store.set(haptics, forKey: "haptics") } }
    var welcomed: Bool { didSet { store.set(welcomed, forKey: "welcomed") } }

    init(store: UserDefaults) {
        self.store = store
        func flag(_ key: String, _ fallback: Bool) -> Bool { store.object(forKey: key) as? Bool ?? fallback }
        func choice<T: RawRepresentable>(_ key: String, _ fallback: T) -> T where T.RawValue == String { store.string(forKey: key).flatMap(T.init) ?? fallback }
        opensAtTop = flag("opensAtTop", false)
        usesTopEdge = flag("usesTopEdge", true)
        size = choice("size", .medium)
        extraHeight = store.double(forKey: "extraHeight")
        glass = flag("glass", true)
        transparency = store.object(forKey: "transparency") as? Double ?? 0.45
        shortcut = store.data(forKey: "shortcut").flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) } ?? .optionV
        keep = choice("keep", .forever)
        pastesOnSelect = flag("pastesOnSelect", true)
        excluded = store.stringArray(forKey: "excluded") ?? []
        animatesPaste = flag("animatesPaste", true)
        // Version 0.1.0 saved "off" as one of the sounds.
        playsSound = flag("playsSound", store.string(forKey: "sound") != "off")
        sound = choice("sound", .soft)
        haptics = flag("haptics", true)
        welcomed = flag("welcomed", false)
    }
}
