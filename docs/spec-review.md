# 仕様の事実確認（2026-12-20）

初版（Gemini との相談）を、Opus の確認エージェント 2 本が実機（M4、macOS 27.3、Xcode 27.3、Swift 6.4.4）と公式文書・公開実装で確かめた結果。初版の写しは作業用の一時ディレクトリにある（リポジトリには入れていない。差分は下の表）。検証用スクリプトも同じ。レビュー（Fable）は、ANE の CLPC（0 件で再現できず）、300MB→354MB、通知の到達、Web の出典などを再現・確認していない。

## 誤り・要修正（実機で確認）

| # | 初版の記述 | 実際 | 根拠 |
|---|---|---|---|
| 1 | ANE は IOReport の `Energy Model` で電力が取れる | **sudo なしでは値が止まっている**（ANE・CPU・DRAM・PCPU が 0.5 秒間隔でも 5 秒間隔でも不変。動くのは GPU Energy のみ）。「更新されないケースに備える」想定が、すでに起きている。代替: AppleCLPC の `CLPC / Energy Counters` をチャンネル ID 直指定で購読。待機時 ANE 0mW、Vision 実行時 約 1.6W | 実機の測定。ID は macmon `src/clpc.rs`（M4 は AppleT8132CLPC）。この ID は解析で得た値で、OS・チップで壊れやすい |
| 2 | `PMP` に ANE の電力がある | PMP の Energy は EACC/PACC/AGX のみ。ANE 系は帯域の床と Events だけ | 実機 |
| 3 | `libIOReport.dylib` を dlopen | ディスク上に実体がない（共有キャッシュ内）。SDK の `usr/lib/libIOReport.tbd` に `-lIOReport` でリンクし、`@_silgen_name` で宣言すれば動く（公開ヘッダなし）。SwiftPM だけの CLI でも可 | 実機 |
| 4 | ネットワーク: `getifaddrs` の差分 | **32bit で巻き戻る**。64bit のはずの `NET_RT_IFLIST2` も同じ値で、en0 では 1KiB 単位に切り捨て。代替: `sysctl {CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFDATA, i, IFDATA_GENERAL}`（64bit、切り捨てなし） | 実機（lo0 に 1GiB 流して `netstat -ib` と比較） |
| 5 | CPU: `host_processor_info` で P/E を区別 | 10 コア分が並んで返るだけで、E が先、P が後（M4: E×6 → P×4）。`hw.perflevel0`=Performance(4)、`perflevel1`=Efficiency(6)。「perflevel0 の数を先頭から」は誤り。P/E 判定は IODeviceTree の `cluster-type` と `logical-cpu-id` で行う。M5 には "Super" 階層があるとの記述あり（未確認）、2 種類と決め打ちしない | 実機 |
| 6 | `NSScreen.main?.safeAreaInsets.top` | `main` はキーウィンドウの画面で、内蔵とは限らない（実機は 3 画面）。`NSScreen.screens` から `auxiliaryTopLeftArea != nil` の画面を選び、`didChangeScreenParametersNotification` で再計算。ノッチ幅 = `R.minX − L.maxX`、高さ = `safeAreaInsets.top`（実測: 幅 185pt、高 32pt、メニューバー 33pt） | 実機、NSScreen.h |
| 7 | `sic alert` がバックグラウンドで `UNUserNotificationCenter` を使う | 素の CLI では `current()` が例外で異常終了（bundleProxy が nil）。`.app/Contents/MacOS/sic` に置けば `current()` は取れるが、Homebrew のシンボリックリンク経由だと `Bundle.main` が bin ディレクトリになり bundle ID が nil。通知が実際に届くかは未確認（権限ダイアログ）。シンボリックリンク経由でも `current()` 自体は例外にならない（レビューで確認）。通知は GUI アプリ側で出す設計にする | 実機 |
| 8 | 配布: GitHub Releases + 自前 Tap | 署名・公証の要件が抜けている。macOS 15 以降は Control-click で Gatekeeper を越えられない。Homebrew 5.0.0 は `--no-quarantine` を非推奨、未署名 Cask を非推奨と告知。6.0.0 以降、サードパーティ Tap は `brew trust` か完全修飾名が要る | Apple News、brew.sh（URL は下） |
| 9 | App Store 対象外の根拠 | 結論は正しい。根拠は審査ガイドライン 2.5.1（公開 API のみ）に加えて 2.4.5(i)（sandbox 必須） | Apple |
| 10 | 「Tahoe / 26 以降」 | 26 で正しい（`glassEffect`、`GlassEffectContainer` は macOS 26.0）。実機は 27.3 で、27 SDK でも `import SwiftUI` のまま使え、非推奨なし。27 限定の API もある（`NSStatusItem.expandedInterfaceDelegate`、`NSGlassEffectView.effectIsInteractive`） | SDK の swiftinterface |

## 正しいと確認できたもの
- GPU: `AGXAccelerator` の `PerformanceStatistics` に `Device Utilization %` あり（実測 17）。
- ANE: `H11ANEIn` は M4 に存在。ただし電源状態（0/1）だけで、稼働度は取れない。「% は取れない」は正しい。
- ディスク速度: 内蔵 SSD（ANS2）上の `IOBlockStorageDriver` の `Statistics` で Bytes (Read)/(Write) が取れる（300MB 書込で約 354MB 増）。Statistics が全 0 のドライバもあり、ディスクイメージは `Device Characteristics` で除外する（macmon 方式）。
- 空き容量: キーは動く。値は大きく違う（available 58GB / important 108GB / opportunistic 46GB / 合計 494GB）。どれが Finder に近いかは未確認。
- NSPanel: ボーダーレス＋`.nonactivatingPanel` でノッチ領域に置ける（level `mainMenu+3`=27。`statusBar`=25 より上）。boring.notch も同方式。
- Cask の `binary "#{appdir}/X.app/Contents/..."` は公式の書式。
- コントラスト比 4.5:1 は WCAG 2.x SC 1.4.3 の通常テキスト。HIG も「コンテンツ層に Liquid Glass を使わない」と一致。
- powermetrics は sudo なしでは実行できない（`ane_power` サンプラーはある）。

## 実機で動いた新しい代替
`@Observable`（Observation）、Swift Testing（`@Test`/`#expect`）、`swift-tools-version: 6.4` + `.macOS(.v27)`（または 6.2 + `.v26` と `.defaultIsolation(MainActor.self)`）、`SMAppService.mainApp` / `.agent(plistName:)`（ヘッダーで確認のみ）。

## 未確認（推測）
- Xcode アプリターゲットに SwiftPM の executable（`sic`）をそのまま同梱できるか。
- ad-hoc 署名・未公証での通知の到達、全画面アプリ上のパネル、ロック画面、macOS 27 でのノッチ周りの変化。
- Energy Model が止まったのがいつからか。再起動や OS 更新で戻るか。
- CLPC の ID が他の OS・チップで使えるか。待機時の CPU Energy が約 12W と高く出た理由。
- 32bit 巻き戻りが lo0 以外でも同じか（en0 は切り捨てを確認、巻き戻りは未試験）。
- Homebrew の 2026 年 9 月の無効化が実施されたかの一次資料。
- サンドボックスでの IOReport/IOKit 購読（制限される可能性が高い、は推測）。

## 決定（ユーザー）
1. 最低 OS: **27**（2026-12-20）。
2. ANE 電力: **CLPC の ID 表を M4 の分だけ持つ**。取れないときは稼働/待機の表示のみ。powermetrics は今は作らない（2026-12-21）。
3. 空き容量の主表示: **`volumeAvailableCapacityKey`**（2026-12-21）。
4. `sic alert`: **(a) GUI アプリが監視・通知、CLI は設定の操作だけ**（2026-12-21）。
5. Apple Developer Program: **まだ入らない**。作者の実機だけで動けばよい。公開は後で考える（2026-12-20）。
6. 並行性: **Swift 6 言語モード**、最新の Swift（2026-12-21）。

## 出典
- https://github.com/vladkens/macmon/blob/main/src/clpc.rs 、`src/sources.rs`
- https://developer.apple.com/app-store/review/guidelines/
- https://developer.apple.com/news/?id=saqachfa
- https://brew.sh/2025/11/12/homebrew-5.0.0
- https://docs.brew.sh/Tap-Trust 、https://docs.brew.sh/Cask-Cookbook
