import AppKit

let controller = AppController()
NSApplication.shared.setActivationPolicy(.accessory)
NSApplication.shared.delegate = controller
NSApplication.shared.run()
