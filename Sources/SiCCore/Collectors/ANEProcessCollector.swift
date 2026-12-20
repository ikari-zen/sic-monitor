import Foundation

/// ANE のプロセス別の情報の純関数。
enum ANEProcessMath {
    /// ri_neural_footprint が 0 より大きいプロセスと、ANE のクライアントを開いているプロセスの和集合。
    /// 読めたプロセスの名前を優先し、読めない（root など）プロセスは Creator の名前を使う。
    /// `clients` が nil（ロードバランサーが見つからない）のときは、メモリ量の分だけ出し、開いているかは不明（nil）にする。
    static func merge(usages: [ProcessUsage], clients: [(pid: Int32, name: String)]?) -> [ANEProcessUsage] {
        let byPID = Dictionary(usages.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        var open: [Int32: String] = [:]
        for c in clients ?? [] where open[c.pid] == nil { open[c.pid] = c.name }
        func isOpen(_ pid: Int32) -> Bool? { clients == nil ? nil : open[pid] != nil }

        var rows: [ANEProcessUsage] = []
        for u in usages where u.neuralFootprintBytes > 0 {
            rows.append(ANEProcessUsage(pid: u.pid, name: u.name, neuralFootprintBytes: u.neuralFootprintBytes, hasClientOpen: isOpen(u.pid)))
        }
        let listed = Set(rows.map(\.pid))
        for (pid, creatorName) in open where !listed.contains(pid) {
            if let u = byPID[pid] {
                rows.append(ANEProcessUsage(pid: pid, name: u.name, neuralFootprintBytes: u.neuralFootprintBytes, hasClientOpen: true))
            } else {
                let name = creatorName.isEmpty ? "(\(pid))" : creatorName
                rows.append(ANEProcessUsage(pid: pid, name: name, neuralFootprintBytes: nil, hasClientOpen: true))
            }
        }
        return rows
    }
}

/// ANE を開いているプロセスと、ANE 用のメモリ量。使用率は取れない（取れるのはこの 2 つだけ）。
/// ANE のロードバランサーが見つからなくても、メモリ量の分は出す（開いているかは不明）。
public actor ANEProcessCollector {
    private static let loadBalancerClass = "H1xANELoadBalancer"
    private let processes = ProcessCollector()

    public init() {}

    public func sample() async -> ANEProcessSnapshot {
        let clients = Self.readClients()
        let snapshot = await processes.sample()
        return ANEProcessSnapshot(timestamp: Date(), processes: ANEProcessMath.merge(usages: snapshot.processes, clients: clients),
                                  unreadableCount: snapshot.unreadableCount)
    }

    /// ロードバランサー（IOResources 直下の ANEDriverRoot）の子のユーザークライアント。見つからなければ nil。
    static func readClients() -> [(pid: Int32, name: String)]? {
        var found = false
        var clients: [(pid: Int32, name: String)] = []
        IOKitHelper.forEachService(matching: loadBalancerClass) { root in
            found = true
            IOKitHelper.forEachChild(of: root) { child in
                if let c = RegistryCreator.creator(of: child) { clients.append(c) }
            }
        }
        return found ? clients : nil
    }
}
