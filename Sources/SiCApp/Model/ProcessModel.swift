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
    private(set) var data: ProcessDetailData?
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var sampler: DetailSampler?

    func open(_ resource: ProcessResource) { setRoute(route.opening(resource)) }
    func goBack() { setRoute(route.goingBack) }
    /// ノッチの詳細パネルなど、概要の外からそのリソースの詳細へ直接行く（今どの画面でも）。
    func jump(to resource: ProcessResource) { setRoute(.detail(resource)) }

    /// ウィンドウを閉じたとき、次に開くと概要から始める（false にすると、詳細画面のまま再開する）。
    func windowClosed(resetToOverview: Bool) {
        if resetToOverview { setRoute(.overview) }
        setWindowVisible(false)
    }

    func setWindowVisible(_ visible: Bool) {
        guard visible != isWindowVisible else { return }
        isWindowVisible = visible
        updatePolling()
    }

    /// アプリ終了時。取得を止め、子プロセス（nettop）を残さない。
    func shutdown() { stopPolling() }

    private func setRoute(_ new: MainWindowRoute) {
        guard new != route else { return }
        route = new
        updatePolling()
    }

    private func updatePolling() {
        guard route.shouldPoll(windowVisible: isWindowVisible), case .detail(let resource) = route else {
            stopPolling()
            return
        }
        guard pollTask == nil else { return }
        data = nil
        // 毎回新しい取得手段（古い基準で長い間隔の平均を出さない）。
        let sampler = resource.makeSampler()
        self.sampler = sampler
        pollTask = Task { [weak self] in
            var gap = Self.firstGap
            while !Task.isCancelled {
                let d = await sampler.sample()
                guard !Task.isCancelled, let self else { return }
                self.data = d
                try? await Task.sleep(for: gap)
                gap = Self.pollInterval
            }
        }
    }

    private func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
        sampler?.stop()
        sampler = nil
    }
}
