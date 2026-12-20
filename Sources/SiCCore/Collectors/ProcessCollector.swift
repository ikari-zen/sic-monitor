import Darwin
import Foundation

/// プロセス名とエネルギー・CPU 時間の変換（純関数）。
enum ProcessMath {
    /// mach_absolute_time の tick を ns に。timebase が不正（denom 0）なら 0。
    static func nanoseconds(ticks: UInt64, numer: UInt32, denom: UInt32) -> Double {
        denom == 0 ? 0 : Double(ticks) * Double(numer) / Double(denom)
    }

    /// CPU 使用率（%、1 コア 100）。user+system の CPU 時間（mach tick）の差分を経過時間で割る。
    /// 差分が取れない（巻き戻り）・経過時間が不正なら 0。
    static func cpuPercent(previousTicks: UInt64, currentTicks: UInt64, numer: UInt32, denom: UInt32, elapsedSeconds: Double) -> Double {
        guard elapsedSeconds.isFinite, elapsedSeconds > 0,
              let d = CounterMath.delta(previous: previousTicks, current: currentTicks) else { return 0 }
        return nanoseconds(ticks: d, numer: numer, denom: denom) / (elapsedSeconds * 1e9) * 100
    }

    /// ri_energy_nj（累積 nJ）の差分から平均電力（W）。
    static func watts(previousNanojoules: UInt64, currentNanojoules: UInt64, elapsedSeconds: Double) -> Double {
        CounterMath.rate(previous: previousNanojoules, current: currentNanojoules, seconds: elapsedSeconds) / 1e9
    }

    /// 表示名。proc_name が空なら実行ファイルのパスの末尾、それも無ければ fallback（レジストリの Creator 名など）、それも無ければ "(pid)"。
    static func displayName(procName: String?, path: String?, fallback: String? = nil, pid: Int32) -> String {
        if let n = procName?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty { return n }
        if let p = path, let last = p.split(separator: "/").last, !last.isEmpty { return String(last) }
        if let f = fallback?.trimmingCharacters(in: .whitespacesAndNewlines), !f.isEmpty { return f }
        return "(\(pid))"
    }
}

/// プロセス別の使用量。proc_listallpids と proc_pid_rusage(RUSAGE_INFO_V6) を読む。sudo 不要。
/// 他ユーザー・root のプロセスは読めないので、数えて飛ばす。最初の sample() は基準のみ（差分の項目は 0）。
public actor ProcessCollector {
    private struct Previous {
        var startTime: UInt64        // ri_proc_start_abstime。PID の再利用を見分ける
        var cpuTicks: UInt64
        var diskRead: UInt64
        var diskWrite: UInt64
        var energyNJ: UInt64
    }

    private static let maxPIDs = 8192
    private static let nameBufferSize = 256
    private static let pathBufferSize = 4 * Int(MAXPATHLEN)

    private var previous: [Int32: Previous] = [:]
    private var names: [Int32: (startTime: UInt64, name: String)] = [:]
    private var previousAt: ContinuousClock.Instant?
    private let clock = ContinuousClock()
    private let timebase: (numer: UInt32, denom: UInt32)

    public init() {
        var tb = mach_timebase_info_data_t()
        mach_timebase_info(&tb)
        timebase = (tb.numer, tb.denom)
    }

    public func sample() -> ProcessSnapshot {
        let now = clock.now
        let elapsed = previousAt.map { CounterMath.seconds(now - $0) } ?? 0
        let isBaseline = previousAt == nil

        var processes: [ProcessUsage] = []
        var unreadable = 0
        var current: [Int32: Previous] = [:]
        var currentNames: [Int32: (startTime: UInt64, name: String)] = [:]

        for pid in Self.listPIDs() {
            guard let info = Self.readUsage(pid: pid) else { unreadable += 1; continue }
            let cpuTicks = info.ri_user_time &+ info.ri_system_time
            let cur = Previous(startTime: info.ri_proc_start_abstime, cpuTicks: cpuTicks,
                               diskRead: info.ri_diskio_bytesread, diskWrite: info.ri_diskio_byteswritten,
                               energyNJ: info.ri_energy_nj)
            current[pid] = cur

            let name: String
            if let cached = names[pid], cached.startTime == cur.startTime {
                name = cached.name
            } else {
                name = Self.resolveName(pid: pid)
            }
            currentNames[pid] = (cur.startTime, name)

            var usage = ProcessUsage(pid: pid, name: name, cpuPercent: 0, footprintBytes: info.ri_phys_footprint,
                                     diskReadBytesPerSec: 0, diskWriteBytesPerSec: 0, energyWatts: 0,
                                     neuralFootprintBytes: info.ri_neural_footprint)
            // 前回と同じプロセス（開始時刻が同じ）のときだけ差分を取る。PID が再利用されていたら基準に戻す。
            if let prev = previous[pid], prev.startTime == cur.startTime {
                usage.cpuPercent = ProcessMath.cpuPercent(previousTicks: prev.cpuTicks, currentTicks: cpuTicks,
                                                          numer: timebase.numer, denom: timebase.denom, elapsedSeconds: elapsed)
                usage.diskReadBytesPerSec = CounterMath.rate(previous: prev.diskRead, current: cur.diskRead, seconds: elapsed)
                usage.diskWriteBytesPerSec = CounterMath.rate(previous: prev.diskWrite, current: cur.diskWrite, seconds: elapsed)
                usage.energyWatts = ProcessMath.watts(previousNanojoules: prev.energyNJ, currentNanojoules: cur.energyNJ,
                                                      elapsedSeconds: elapsed)
            }
            processes.append(usage)
        }

        previous = current
        names = currentNames
        previousAt = now
        return ProcessSnapshot(timestamp: Date(), processes: processes, unreadableCount: unreadable, isBaseline: isBaseline)
    }

    private static func listPIDs() -> [Int32] {
        var pids = [Int32](repeating: 0, count: maxPIDs)
        let bytes = proc_listallpids(&pids, Int32(maxPIDs * MemoryLayout<Int32>.size))
        guard bytes > 0 else { return [] }
        // 戻り値は PID の個数（バイト数ではない）。0 は無効な枠。
        return pids.prefix(min(Int(bytes), maxPIDs)).filter { $0 > 0 }
    }

    private static func readUsage(pid: Int32) -> rusage_info_v6? {
        var info = rusage_info_v6()
        let result = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V6, $0) }
        }
        return result == 0 ? info : nil
    }

    /// NUL 終端の C 文字列バッファから UTF-8 の String に。
    private static func string(_ buffer: [CChar]) -> String {
        String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    static func resolveName(pid: Int32, fallback: String? = nil) -> String {
        var nameBuf = [CChar](repeating: 0, count: nameBufferSize)
        let nameLen = proc_name(pid, &nameBuf, UInt32(nameBufferSize))
        let procName = nameLen > 0 ? Self.string(nameBuf) : nil
        var path: String?
        if (procName ?? "").isEmpty {
            var pathBuf = [CChar](repeating: 0, count: pathBufferSize)
            if proc_pidpath(pid, &pathBuf, UInt32(pathBufferSize)) > 0 { path = Self.string(pathBuf) }
        }
        return ProcessMath.displayName(procName: procName, path: path, fallback: fallback, pid: pid)
    }
}
