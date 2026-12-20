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

/// 起動した子プロセスを、どのスレッドからでも止められるように持つ箱。
private final class ChildProcessBox: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var terminated = false

    /// 止める指示の後に起動が間に合っても、すぐ止める（孤児にしない）。
    func set(_ p: Process?) {
        lock.lock()
        if terminated { lock.unlock(); if let p, p.isRunning { p.terminate() }; return }
        process = p
        lock.unlock()
    }

    /// 自分が起動した子プロセスだけを terminate する。
    func terminate() {
        lock.lock()
        terminated = true
        let p = process
        process = nil
        lock.unlock()
        if let p, p.isRunning { p.terminate() }
    }
}

/// ネットワークのプロセス別の速度。`nettop -P -L 0 -s 1` を子プロセスとして常駐させ、毎秒のブロックを前回との差分にする。
/// 1 回ずつ起動すると 1 回あたり約 5 秒かかるので常駐させる。`stop()` / `terminateNow()` で必ず止める。
public actor NetworkProcessCollector {
    private static let executable = "/usr/bin/nettop"
    private static let arguments = ["-P", "-L", "0", "-s", "1", "-J", "bytes_in,bytes_out"]

    private let box = ChildProcessBox()
    private let clock = ContinuousClock()
    private var readerTask: Task<Void, Never>?
    private var started = false
    private var ended = false
    private var formatError: String?

    private var currentRows: [NettopParser.Row] = []
    private var currentStart: ContinuousClock.Instant?
    private var previousCumulative: [Int32: (bytesIn: UInt64, bytesOut: UInt64)] = [:]
    private var previousStart: ContinuousClock.Instant?
    private var latest: [NetworkProcessUsage] = []
    private var blocks = 0

    public init() {}

    /// 起動する（2 回目以降は何もしない）。起動できなければ throw。
    public func start() throws {
        guard !started else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: Self.executable)
        process.arguments = Self.arguments
        // パイプだと nettop の stdout が 4 KB ごとのまとめ書きになり、ブロックが数秒遅れて塊で届く（実機で確認）。
        // 疑似端末にすると行ごとに出るので、到着時刻を測定時刻として使える。
        var master: Int32 = -1, slave: Int32 = -1
        guard openpty(&master, &slave, nil, nil, nil) == 0 else {
            throw CollectorError.unavailable("疑似端末を作れません（errno \(errno)）")
        }
        let slaveHandle = FileHandle(fileDescriptor: slave, closeOnDealloc: false)
        process.standardOutput = slaveHandle
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch {
            close(slave); close(master)
            throw CollectorError.unavailable("nettop を起動できません: \(error.localizedDescription)")
        }
        close(slave)   // 親側のスレーブは閉じる（子が終わったら master が EOF になる）
        started = true
        box.set(process)
        let handle = FileHandle(fileDescriptor: master, closeOnDealloc: true)
        readerTask = Task { [weak self] in
            do {
                for try await line in handle.bytes.lines {
                    guard let self else { return }
                    await self.ingest(line)
                }
            } catch {}
            await self?.readerFinished()
        }
    }

    /// 最新の速度。まだ 2 ブロック届いていなければ基準（isBaseline）。
    public func sample() throws -> NetworkProcessSnapshot {
        if let formatError { throw CollectorError.unavailable(formatError) }
        if started, ended, blocks == 0 { throw CollectorError.unavailable("nettop が出力なしで終了しました") }
        return NetworkProcessSnapshot(timestamp: Date(), processes: latest, isBaseline: blocks < 2)
    }

    /// 止める。子プロセスを terminate し、読み取りを終える。
    public func stop() {
        terminateNow()
        readerTask?.cancel()
        readerTask = nil
    }

    /// actor を待たずに、どこからでも子プロセスを止める（アプリ終了時）。
    public nonisolated func terminateNow() { box.terminate() }

    private func ingest(_ rawLine: String) {
        let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return }
        if NettopParser.isHeader(line) {
            finishBlock()
            currentStart = clock.now
            return
        }
        guard currentStart != nil else {
            formatError = "nettop の出力を解釈できません（先頭行が想定と違います）"
            return
        }
        if let row = NettopParser.parseRow(line) {
            currentRows.append(row)
        } else {
            formatError = "nettop の出力を解釈できません（行の形式が想定と違います）"
        }
    }

    private func finishBlock() {
        guard let start = currentStart else { return }
        let elapsed = previousStart.map { CounterMath.seconds(start - $0) } ?? 0
        latest = NettopParser.rates(previous: previousCumulative, current: currentRows, elapsedSeconds: elapsed)
        previousCumulative = Dictionary(currentRows.map { ($0.pid, ($0.bytesIn, $0.bytesOut)) }, uniquingKeysWith: { _, last in last })
        previousStart = start
        currentRows = []
        blocks += 1
    }

    private func readerFinished() { ended = true }
}
