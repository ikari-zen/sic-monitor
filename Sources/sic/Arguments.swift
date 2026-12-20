import Foundation
import SiCCore

/// `sic ps` で見るリソース。
enum PSKind: Equatable {
    case cpu, gpu, network, ane
}

enum Command: Equatable {
    case live
    case json(once: Bool)
    case gui
    case open
    case alert(AlertAction, json: Bool)
    case ps(json: Bool, kind: PSKind)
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
        if args.first == "alert" {
            var options = Options()
            let (action, json) = try AlertAction.parse(Array(args.dropFirst()))
            options.command = .alert(action, json: json)
            return options
        }
        if args.first == "ps" {
            var options = Options()
            let rest = Array(args.dropFirst())
            var kind = PSKind.cpu
            var json = false
            for a in rest {
                switch a {
                case "--json": json = true
                case "--gpu": kind = .gpu
                case "--net": kind = .network
                case "--ane": kind = .ane
                default: throw ArgumentError(description: "sic ps の引数は --json、--gpu、--net、--ane です")
                }
            }
            options.command = .ps(json: json, kind: kind)
            return options
        }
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
                guard i < args.count, let secs = Double(args[i]), !secs.isNaN, secs > 0 else {
                    throw ArgumentError(description: "--interval には正の秒数が必要です")
                }
                options.interval = Monitor.interval(seconds: secs)
            case "gui": subcommand = .gui
            case "open": subcommand = .open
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
      sic gui | sic open       SiC Monitor.app を起動・前面に出す
      sic ps [--gpu|--net|--ane] [--json]
                               プロセス別の使用量を上位 30 件、1 回出力（CPU 降順。既定は CPU）
      sic alert list           アラートのルール一覧（--json 対応）
      sic alert enable <id> | disable <id>
      sic alert set <id> [--threshold N] [--duration 秒] [--cooldown 秒]
      sic alert add <id> --metric <名前> --above|--below --threshold N [--duration 秒] [--cooldown 秒]
      sic alert remove <id>
      sic alert test           通知の確認方法の説明
      sic --help               このヘルプ
    """
}
