import AppKit

// 通常のアプリ（Dock にアイコンを出し、メニューバーに自分のメニューを持つ）。ノッチの常駐表示は別に出る。
let app = NSApplication.shared
let controller = AppController(arguments: CommandLine.arguments)
app.delegate = controller
app.setActivationPolicy(.regular)
app.run()
