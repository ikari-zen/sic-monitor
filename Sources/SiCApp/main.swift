import AppKit

// Dock に出さない（Info.plist の LSUIElement と同じ。.app にせず直接起動したときのため）。
let app = NSApplication.shared
let controller = AppController(arguments: CommandLine.arguments)
app.delegate = controller
app.setActivationPolicy(.accessory)
app.run()
