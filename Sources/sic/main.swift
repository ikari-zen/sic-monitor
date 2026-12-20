import Foundation
import SiCCore

private enum ANSI {
    static let hideCursor = "\u{1B}[?25l"
    static let showCursor = "\u{1B}[?25h"
    static let home = "\u{1B}[H"
    static let clearLine = "\u{1B}[K"
    static let clearBelow = "\u{1B}[J"
    static let clearScreen = "\u{1B}[2J"
}

private let usageExitCode: Int32 = 64

func writeStderr(_ s: String) {
    FileHandle.standardError.write(Data((s + "\n").utf8))
}

private func runLive(_ monitor: Monitor) async {
    // Ctrl-C でカーソルを戻して終了する。
    signal(SIGINT, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
    source.setEventHandler {
        print(ANSI.showCursor, terminator: "")
        fflush(stdout)
        exit(0)
    }
    source.resume()

    print(ANSI.hideCursor + ANSI.clearScreen, terminator: "")
    for await snapshot in monitor.stream() {
        let body = Renderer.render(snapshot).map { $0 + ANSI.clearLine }.joined(separator: "\n")
        print(ANSI.home + body + "\n" + ANSI.clearBelow, terminator: "")
        fflush(stdout)
    }
}

private func runJSON(_ monitor: Monitor, once: Bool) async -> Int32 {
    do {
        if once {
            _ = await monitor.snapshot()
            try? await Task.sleep(for: monitor.interval)
            print(try SnapshotJSON.line(await monitor.snapshot()))
        } else {
            for await snapshot in monitor.stream() {
                print(try SnapshotJSON.line(snapshot))
                fflush(stdout)
            }
        }
        return 0
    } catch {
        writeStderr("sic: JSON の出力に失敗: \(error)")
        return 1
    }
}

private func main() async -> Int32 {
    let options: Options
    do { options = try Arguments.parse(Array(CommandLine.arguments.dropFirst())) } catch {
        writeStderr("sic: \(error)\n\n" + Arguments.help)
        return usageExitCode
    }
    switch options.command {
    case .help:
        print(Arguments.help)
        return 0
    case .gui, .open:
        return await GUILauncher.launch()
    case .ps(let json, let kind):
        return await PSCommand.run(kind: kind, json: json)
    case .alert(let action, let json):
        return AlertCommand.run(action, json: json)
    case .json(let once):
        return await runJSON(Monitor(interval: options.interval), once: once)
    case .live:
        await runLive(Monitor(interval: options.interval))
        return 0
    }
}

exit(await main())
