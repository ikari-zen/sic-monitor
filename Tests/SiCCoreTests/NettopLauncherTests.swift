import Foundation
import Testing
@testable import SiCCore

@Test func controlCharactersInNamesAreReplaced() {
    #expect("a\u{1B}[31mred\u{7}\n".sanitizedForTerminal == "a?[31mred??")
    #expect("\u{85}x\u{9B}".sanitizedForTerminal == "?x?")
    #expect("Safari 日本語 🧪".sanitizedForTerminal == "Safari 日本語 🧪")
}

/// sh を起動して、終わるまで待つ（上限つき）。標準入力のパイプは開けたままにする。
private func runLauncher(nettop: String, args: [String], closeStdinAfter: Double? = nil) throws -> (exited: Bool, seconds: Double) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: NettopLauncher.shell)
    p.arguments = NettopLauncher.arguments(nettop: nettop, nettopArguments: args)
    let pipe = Pipe()
    p.standardInput = pipe
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    try p.run()
    let start = Date()
    if let closeStdinAfter {
        Thread.sleep(forTimeInterval: closeStdinAfter)
        try pipe.fileHandleForWriting.close()
    }
    let deadline = start + 6
    while p.isRunning, Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
    let exited = !p.isRunning
    if !exited { p.terminate(); try? pipe.fileHandleForWriting.close() }
    return (exited, Date().timeIntervalSince(start))
}

@Test func launcherExitsWhenNettopEndsOnItsOwn() throws {
    // 標準入力は開けたまま。nettop の代わりの sleep が終われば、sh も終わる（以前は終わらなかった）。
    let r = try runLauncher(nettop: "/bin/sleep", args: ["1"])
    #expect(r.exited)
    #expect(r.seconds < 4)
}

@Test func launcherStopsNettopWhenStdinCloses() throws {
    let r = try runLauncher(nettop: "/bin/sleep", args: ["30"], closeStdinAfter: 0.5)
    #expect(r.exited)
    #expect(r.seconds < 4)
}

@Test func launcherUsesAbsoluteNettopPath() {
    #expect(NettopLauncher.nettopPath == "/usr/bin/nettop")
    #expect(NettopLauncher.script(nettop: NettopLauncher.nettopPath).hasPrefix("/usr/bin/nettop "))
}
