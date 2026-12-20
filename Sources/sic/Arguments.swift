import Foundation
import SiCCore

enum Command: Equatable {
    case live
    case json(once: Bool)
    case gui
    case open
    case alert
    case help
}

struct Options: Equatable {
    var command: Command = .live
    var interval: Duration = .seconds(1)
}

struct ArgumentError: Error, CustomStringConvertible {
    var description: String
}

enum Arguments {
    static func parse(_ args: [String]) throws -> Options {
        var options = Options()
        var json = false, once = false
        var subcommand: Command?
        var i = 0
        while i < args.count {
            let a = args[i]
            switch a {
            case "--json": json = true
            case "--once": once = true
            case "--help", "-h": subcommand = .help
            case "--interval":
                i += 1
                guard i < args.count, let secs = Double(args[i]), secs.isFinite, secs > 0 else {
                    throw ArgumentError(description: "--interval には正の秒数が必要です")
                }
                options.interval = Monitor.clamp(.milliseconds(Int64((secs * 1000).rounded())))
            case "gui": subcommand = .gui
            case "open": subcommand = .open
            case "alert": subcommand = .alert
            default: throw ArgumentError(description: "不明な引数: \(a)")
            }
            i += 1
        }
        if let subcommand { options.command = subcommand }
        else if json { options.command = .json(once: once) }
        else if once { throw ArgumentError(description: "--once は --json と一緒に使います") }
        return options
    }

    static let help = """
    sic - SiC Monitor CLI

    使い方:
      sic                      ターミナルでライブ表示（Ctrl-C で終了）
      sic --json               1 秒ごとに 1 行の JSON（JSON Lines）
      sic --json --once        2 回サンプリングして 2 回目を 1 行出力
      sic --interval <秒>      更新間隔（0.5〜1.0 秒に丸める。既定 1.0）
      sic gui | sic open       未実装
      sic alert                未実装
      sic --help               このヘルプ
    """
}
