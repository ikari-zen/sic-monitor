import Foundation

/// nettop の CSV 出力の解釈と差分（純関数）。出力形式は非公開・未文書。
enum NettopParser {
    /// 毎秒のブロックの先頭行。
    static let header = ",bytes_in,bytes_out,"

    struct Row: Equatable {
        var pid: Int32
        var name: String
        var bytesIn: UInt64
        var bytesOut: UInt64
    }

    static func isHeader(_ line: String) -> Bool {
        line.trimmingCharacters(in: .whitespacesAndNewlines) == header
    }

    /// "名前.pid,bytes_in,bytes_out," の 1 行。名前に "." や "," があってもよいよう、後ろから分ける。
    static func parseRow(_ line: String) -> Row? {
        var parts = line.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        if parts.last == "" { parts.removeLast() }
        guard parts.count >= 3, let out = UInt64(parts[parts.count - 1]), let input = UInt64(parts[parts.count - 2]) else { return nil }
        let label = parts.dropLast(2).joined(separator: ",")
        guard let dot = label.lastIndex(of: "."),
              let pid = Int32(label[label.index(after: dot)...]), pid >= 0 else { return nil }
        let name = String(label[..<dot])
        return Row(pid: pid, name: name, bytesIn: input, bytesOut: out)
    }

    /// ブロックを失敗とみなすか。読めない行が、読めた行より多いときだけ（1 行の想定外では失敗にしない）。
    static func isBlockFailed(goodRows: Int, badLines: Int) -> Bool {
        badLines > goodRows
    }

    /// 前回の累積との差分から B/s。前回が無い（初回・新しい pid）・巻き戻り（pid の再利用など）は 0。
    static func rates(previous: [Int32: (bytesIn: UInt64, bytesOut: UInt64)], current: [Row], elapsedSeconds: Double) -> [NetworkProcessUsage] {
        current.map { row in
            guard let prev = previous[row.pid] else {
                return NetworkProcessUsage(pid: row.pid, name: row.name, rxBytesPerSec: 0, txBytesPerSec: 0)
            }
            return NetworkProcessUsage(
                pid: row.pid, name: row.name,
                rxBytesPerSec: CounterMath.rate(previous: prev.bytesIn, current: row.bytesIn, seconds: elapsedSeconds),
                txBytesPerSec: CounterMath.rate(previous: prev.bytesOut, current: row.bytesOut, seconds: elapsedSeconds))
        }
    }
}

/// nettop を包む sh のスクリプト。引数は nettop に渡る。
/// - nettop は絶対パスで起動する（PATH 上の偽物を実行しない）。
/// - 標準入力（親が持つパイプ）が EOF になる = 親が止めた・死んだとき、nettop を kill して終わる。
///   疑似端末の master が閉じても nettop には SIGHUP が届かない（制御端末ではない）ので、パイプで親の死を見る。
///   パイプの監視は裏のサブシェルで行い、sh 本体は `wait` で nettop の終了を待つ。
///   これで nettop が自分で終わったときも sh が終わり、疑似端末の master に EOF が届いて再起動の判断ができる。
/// - TERM / HUP / INT でも nettop を kill して終わる。
enum NettopLauncher {
    static let shell = "/bin/sh"
    static let nettopPath = "/usr/bin/nettop"
    static func script(nettop: String) -> String {
        #"\#(nettop) "$@" & N=$!; (while read -r _; do :; done; kill $N 2>/dev/null) <&0 & W=$!; "#
            + #"trap 'kill $N $W 2>/dev/null' EXIT; trap 'exit 0' TERM HUP INT; wait $N"#
    }
    static let nettopArguments = ["-P", "-L", "0", "-s", "1", "-J", "bytes_in,bytes_out"]
    static func arguments(nettop: String = nettopPath, nettopArguments: [String] = nettopArguments) -> [String] {
        ["-c", script(nettop: nettop), "sh"] + nettopArguments
    }
}

/// 起動した子プロセスを、どのスレッドからでも止められるように持つ箱。
private final class ChildProcessBox: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var stdinWriter: FileHandle?
    private var terminated = false

    /// 止める指示の後に起動が間に合っても、すぐ止める（孤児にしない）。
    func set(_ p: Process, stdinWriter: FileHandle) {
        lock.lock()
        if terminated {
            lock.unlock()
            Self.stop(p, stdinWriter)
            return
        }
        process = p
        self.stdinWriter = stdinWriter
        lock.unlock()
    }

    /// 次の起動のために、止めた状態を戻す。
    func reset() {
        lock.lock()
        terminated = false
        process = nil
        stdinWriter = nil
        lock.unlock()
    }

    /// 自分が起動した子プロセスだけを止める。
    func terminate() {
        lock.lock()
        terminated = true
        let p = process, w = stdinWriter
        process = nil
        stdinWriter = nil
        lock.unlock()
        if let p, let w { Self.stop(p, w) }
    }

    private static func stop(_ p: Process, _ writer: FileHandle) {
        try? writer.close()                       // sh が EOF を見て nettop を kill する
        if p.isRunning { p.terminate() }          // 念のため TERM（sh の trap が nettop を kill する）
    }
}

/// ネットワークのプロセス別の速度。`nettop -P -L 0 -s 1` を子プロセスとして常駐させ、毎秒のブロックを前回との差分にする。
/// 1 回ずつ起動すると 1 回あたり約 5 秒かかるので常駐させる。`stop()` / `terminateNow()` で必ず止める。
/// nettop が途中で終わったら、1 回だけ再起動を試す。
public actor NetworkProcessCollector {
    private static let maxRestarts = 1
    /// 最初のヘッダーより前にこれだけ行が来たら、形式が違うとみなす。
    private static let maxPreHeaderLines = 3

    private let box = ChildProcessBox()
    private let clock = ContinuousClock()
    private var readerTask: Task<Void, Never>?
    private var started = false
    private var ended = false
    private var stoppedByUs = false
    private var restarts = 0
    /// 再起動したとき、古い読み取りの遅れて届く行や終了通知を捨てるための世代。
    private var generation = 0
    private var formatError: String?

    private var currentRows: [NettopParser.Row] = []
    private var badLines = 0
    private var preHeaderLines = 0
    private var currentStart: ContinuousClock.Instant?
    private var previousCumulative: [Int32: (bytesIn: UInt64, bytesOut: UInt64)] = [:]
    private var previousStart: ContinuousClock.Instant?
    private var latest: [NetworkProcessUsage] = []
    private var blocks = 0

    public init() {}

    /// 起動する。起動済みなら何もしない。nettop が終わっていたら、1 回だけ再起動する。起動できなければ throw。
    public func start() throws {
        if started {
            guard ended, !stoppedByUs, restarts < Self.maxRestarts else { return }
            restarts += 1
            resetState()
        }
        try launch()
    }

    /// 最新の速度。まだ 2 ブロック届いていなければ基準（isBaseline）。
    public func sample() throws -> NetworkProcessSnapshot {
        if ended { throw CollectorError.unavailable("nettop が終了しました") }
        if let formatError { throw CollectorError.unavailable(formatError) }
        return NetworkProcessSnapshot(timestamp: Date(), processes: latest, isBaseline: blocks < 2)
    }

    /// 止める。子プロセスを止め、読み取りを終える。
    public func stop() {
        stoppedByUs = true
        terminateNow()
        readerTask?.cancel()
        readerTask = nil
    }

    /// actor を待たずに、どこからでも子プロセスを止める（アプリ終了時）。
    public nonisolated func terminateNow() { box.terminate() }

    private func resetState() {
        generation += 1
        ended = false
        formatError = nil
        currentRows = []
        badLines = 0
        preHeaderLines = 0
        currentStart = nil
        previousCumulative = [:]
        previousStart = nil
        latest = []
        blocks = 0
        box.reset()
        readerTask?.cancel()
        readerTask = nil
    }

    private func launch() throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: NettopLauncher.shell)
        process.arguments = NettopLauncher.arguments()
        // パイプだと nettop の stdout が 4 KB ごとのまとめ書きになり、ブロックが数秒遅れて塊で届く（実機で確認）。
        // 疑似端末にすると行ごとに出るので、到着時刻を測定時刻として使える。
        var master: Int32 = -1, slave: Int32 = -1
        guard openpty(&master, &slave, nil, nil, nil) == 0 else {
            throw CollectorError.unavailable("疑似端末を作れません（errno \(errno)）")
        }
        let stdinPipe = Pipe()
        process.standardInput = stdinPipe
        process.standardOutput = FileHandle(fileDescriptor: slave, closeOnDealloc: false)
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch {
            close(slave); close(master)
            throw CollectorError.unavailable("nettop を起動できません: \(error.localizedDescription)")
        }
        close(slave)   // 親側のスレーブは閉じる（子が終わったら master が EOF になる）
        started = true
        box.set(process, stdinWriter: stdinPipe.fileHandleForWriting)
        let handle = FileHandle(fileDescriptor: master, closeOnDealloc: true)
        let generation = self.generation
        readerTask = Task { [weak self] in
            do {
                for try await line in handle.bytes.lines {
                    guard let self else { return }
                    await self.ingest(line, generation: generation)
                }
            } catch {}
            await self?.readerFinished(generation: generation)
        }
    }

    private func ingest(_ rawLine: String, generation: Int) {
        guard generation == self.generation else { return }
        let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return }
        if NettopParser.isHeader(line) {
            finishBlock()
            currentStart = clock.now
            return
        }
        guard currentStart != nil else {
            preHeaderLines += 1
            if blocks == 0, preHeaderLines >= Self.maxPreHeaderLines {
                formatError = "nettop の出力を解釈できません（先頭行が想定と違います）"
            }
            return
        }
        if let row = NettopParser.parseRow(line) { currentRows.append(row) } else { badLines += 1 }
    }

    private func finishBlock() {
        guard let start = currentStart else { return }
        defer { currentRows = []; badLines = 0 }
        // 想定外の行が多いブロックだけ失敗にする。次のブロックが読めれば回復する。
        if NettopParser.isBlockFailed(goodRows: currentRows.count, badLines: badLines) {
            formatError = "nettop の出力を解釈できません（行の形式が想定と違います）"
            return
        }
        formatError = nil
        let elapsed = previousStart.map { CounterMath.seconds(start - $0) } ?? 0
        latest = NettopParser.rates(previous: previousCumulative, current: currentRows, elapsedSeconds: elapsed)
        previousCumulative = Dictionary(currentRows.map { ($0.pid, ($0.bytesIn, $0.bytesOut)) }, uniquingKeysWith: { _, last in last })
        previousStart = start
        blocks += 1
    }

    private func readerFinished(generation: Int) {
        if generation == self.generation { ended = true }
    }
}
