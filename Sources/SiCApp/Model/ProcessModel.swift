import Foundation
import Observation
import SiCCore

/// 詳細画面のためのプロセス取得。詳細画面が見えている間だけ `pollInterval` ごとに取り、戻る・隠すと止める。
@MainActor
@Observable
final class ProcessModel {
    static let pollInterval: Duration = .seconds(2)
    /// 基準を取ってから最初の差分までは短くして、表示を早く出す。
    static let firstGap: Duration = .seconds(1)

    private(set) var route: MainWindowRoute = .overview
    private(set) var isWindowVisible = false
    private(set) var snapshot: ProcessSnapshot?
    @ObservationIgnored private var pollTask: Task<Void, Never>?

    func open(_ resource: ProcessResource) { setRoute(route.opening(resource)) }
    func goBack() { setRoute(route.goingBack) }

    func setWindowVisible(_ visible: Bool) {
        guard visible != isWindowVisible else { return }
        isWindowVisible = visible
        updatePolling()
    }

    private func setRoute(_ new: MainWindowRoute) {
        guard new != route else { return }
        route = new
        updatePolling()
    }

    private func updatePolling() {
        if route.shouldPoll(windowVisible: isWindowVisible) {
            guard pollTask == nil else { return }
            snapshot = nil
            // 毎回新しい collector（古い基準で長い間隔の平均を出さない）。
            pollTask = Task { [weak self] in
                let collector = ProcessCollector()
                var gap = Self.firstGap
                while !Task.isCancelled {
                    let s = await collector.sample()
                    guard let self, !Task.isCancelled else { return }
                    self.snapshot = s
                    try? await Task.sleep(for: gap)
                    gap = Self.pollInterval
                }
            }
        } else {
            pollTask?.cancel()
            pollTask = nil
        }
    }
}
