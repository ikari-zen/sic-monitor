# プロジェクト概要: SiC Monitor

> 状態: 第 3 版（2026-12-21。GUI は Xcode プロジェクトでなく SwiftPM + bundle.sh に変更。作者の実機で動かすことを優先。公開前に Xcode プロジェクトへ移すか見直す）。初版（Gemini との相談）を、実機（M4 MacBook Pro、macOS 27.3、Xcode 27.3、Swift 6.4）で確かめて直した。直した箇所と根拠は `docs/spec-review.md`。ユーザーの決定（2026-12-20/21）は各所に記す。決定待ちは【未決】と書く（現在なし）。

macOS（Apple Silicon、検証環境: M4 MacBook Pro）向けの軽量なネイティブリソース監視アプリ。
標準のアクティビティモニタでは確認できない **Apple Neural Engine (NPU/ANE)** の稼働状況を含め、システムリソースを美しく可視化する。

- **名称の由来**: モアサナイト（Moissanite / 炭化ケイ素 **SiC**）。Apple Silicon（Si）にちなみつつ、高い屈折率と透明感を持つ鉱石を Liquid Glass の UI 表現に重ねている。

## 技術スタック・方針
- **言語**: すべて **Swift** で統一する（FFI 等のオーバーヘッドや構成の複雑化を避ける）。Swift 6.4。状態管理は `@Observable`、テストは Swift Testing（実機でビルド・実行は確認済み）。**Swift 6 言語モード**（2026-12-21 ユーザー決定。新規なので最新の Swift を使う。Xcode 27.3 同梱の Swift 6.4.4）。
- **UI**: **SwiftUI + AppKit**（**macOS 26 以降**の Liquid Glass。`glassEffect`、`GlassEffectContainer` は macOS 26.0 から。27 SDK でも `import SwiftUI` でそのまま使え、非推奨なし）。グラフ描画は **Swift Charts**。**最低 OS は macOS 27（2026-12-20 ユーザー決定。まずは作者の実機で動けばよい）。** `NSStatusItem.expandedInterfaceDelegate` などの 27 の API を使ってよい。
- **権限**: **`sudo` 不要**で動作させる（`IOReport`、`IOKit`、sysctl 等）。
  - **すでに起きている問題**: この実機（M4、macOS 27.3）で、sudo なしでは IOReport の `Energy Model` の ANE・CPU・DRAM の値が更新されない（GPU Energy は動く。いつから止まったか、再起動や OS 更新で戻るか、sudo なら動くかは未確認）。ANE の電力の取り方の案: AppleCLPC の `CLPC / Energy Counters` をチャンネル ID 直指定で購読する（確認エージェントの 1 本が実機で動作確認。レビュー側では再現できていない。`IOReportCopyChannelsInGroup` では 0 件）。ID は macmon の解析によるチップ×OS ごとの表で、壊れやすい。
  - プロバイダー層を抽象化し、取り方を切り替えられる設計にする。**決定（2026-12-21）: CLPC の ID 表は作者の M4（AppleT8132CLPC）の分だけ持つ。** 取れない（ID が合わない、値が更新されない）ときは、ANE は稼働/待機の表示だけに落とす。`powermetrics` へのフォールバックは今は作らない（将来の拡張として、抽象化した層の差し替えで足せる形だけ保つ）。CLPC がレビュー側で再現できていないので、最初のスパイクで自分の手元で確かめる。
- **配布**: 非公開 API（`IOReport`）を使うため Mac App Store は対象外（審査ガイドライン 2.5.1「公開 API のみ」、2.4.5(i) の sandbox 必須による）。App Sandbox は使わない前提（sandbox 下で IOReport / IOKit が制限されるかは未検証。2.4.5(i) により App Store 版は成立しない）。GitHub Releases（DMG/ZIP）＋ 自前の **Homebrew Tap（Cask）** を想定。**Apple Developer Program にはまだ入らない（2026-12-20 ユーザー決定）。まずは作者の実機だけで動けばよく、公開するかは動いたあとに考える。** 当面は手元でのビルド（ad-hoc 署名）で足りる。公開するときに入る場合は、Developer ID 署名＋Hardened Runtime＋公証＋staple を行い、同梱の `sic` にも同じ署名を付ける（Hardened Runtime 下で IOReport が動くかは未検証。スパイクで確かめる）。公開時に入らない場合は、利用者に「設定 > プライバシーとセキュリティ > このまま開く」の手順が要る（macOS 15 以降、未公証のアプリは Control-click で開けない）。Homebrew は 5.0.0 で未署名の Cask を非推奨とし、6.0.0 以降はサードパーティ Tap に `brew trust` か完全修飾名が要る。実機の Homebrew は 7.0.21 で、7 系での未署名 Cask の現状は未確認。

## アーキテクチャ（Swift Package 構成）

    SiCMonitor/
    ├── Package.swift
    ├── Sources/
    │   ├── SiCCore/           # CPU / GPU / ANE / Disk / Network 各コレクター・集計
    │   │   ├── Collectors/
    │   │   ├── Models/        # SystemSnapshot, AlertRule 等
    │   │   └── Monitor.swift  # 定期サンプリング（0.5〜1.0秒）＆閾値判定
    │   └── sic/               # CLI バイナリ（ライブ表示 / JSON 出力 / GUI 起動）
    ├── Sources/SiCApp/        # GUI アプリ（NSPanel ノッチUI / Liquid Glass / 通知）。SwiftPM の executable
    └── scripts/bundle.sh      # SiC Monitor.app を組み立てる（Info.plist、sic 同梱、ad-hoc 署名）

- `libIOReport` は、SDK の `usr/lib/libIOReport.tbd` に `-lIOReport`（SwiftPM は `linkedLibrary("IOReport")`）でリンクし、`@_silgen_name` で関数を宣言する（公開ヘッダはない）。SwiftPM だけの CLI でも動く（実機で確認）。dlopen は使わない。
- GUI アプリ（`SiC Monitor.app`）内に CLI バイナリ `sic` を同梱し、Homebrew Cask の `binary "#{appdir}/SiC Monitor.app/Contents/…/sic"` でコマンドラインから呼べるようにする。Cask の `binary` はシンボリックリンクで、その経由だと `Bundle.main` が bin ディレクトリになり、`Bundle.main` から bundle ID が取れない。アプリの bundle ID は定数で持ち、`NSWorkspace.urlForApplication(withBundleIdentifier:)` で探す。
- **未検証**: Xcode のアプリターゲットに SwiftPM の executable（`sic`）をそのまま同梱できるか（Xcode 側に CLI ターゲットを作るか、Copy Files で足す必要があると推測）。スパイクで確かめる。

## 監視対象メトリクスと取得方法（すべて `sudo` 不要が基本。実機の確認結果を含む。未確認の点は各項目に明記）
1. **CPU 使用率**
   - `host_processor_info` でコア別の差分を取る。**P/E の区別は返らない**。10 コアが並んで返り、E が先、P が後（M4: E×6 → P×4）。`hw.perflevel0`（Performance、4）の数だけ先頭から取っても P にならない。P/E の判定は IODeviceTree の `cpus` の `cluster-type` と `logical-cpu-id` で行い、P/E の 2 種類と決め打ちしない（M5 に "Super" 階層があるとの情報があるが未確認）。
2. **GPU 使用率**
   - `IOKit`: `AGXAccelerator`（M4 は `AGXAcceleratorG16G`）の `PerformanceStatistics` の `Device Utilization %`（ほかに `Renderer`/`Tiler Utilization %`）。実機で値が出ることを確認。
3. **NPU (ANE) 稼働状況**
   - 電力は上記の CLPC Energy Counters（待機時 0mW、Vision 実行時 約 1.6W を実機で確認）。`H11ANEIn` は M4 に存在するが、取れるのは電源状態（0/1）だけ。`PMP` に ANE の電力はない。
   - 厳密な「%」は取れない（実機で確認）ため、**消費電力（mW/W）**を「稼働強度」として表示する。ステート／稼働ヒストグラムは ANE には存在しない。
4. **ディスク空き容量**
   - `URL.resourceValues(forKeys:)` の `volumeAvailableCapacityKey` / `…ForImportantUsageKey` / `…ForOpportunisticUsageKey`。実機では値が大きく違う（58GB / 108GB / 46GB）。**主表示は `volumeAvailableCapacityKey`（2026-12-21 ユーザー決定。今すぐ使える本当の空き）。** 他の 2 つは使わないか、詳細表示の参考に留める。
5. **ディスクアクセス速度・発生状況**
   - `IOKit`: 内蔵 SSD 上の `IOBlockStorageDriver` の `Statistics`（内蔵かどうかは名前ではなく `Physical Interconnect Location` / `Medium Type` 等の属性で判定する。実機のコントローラのクラスは `AppleANS3CGv2Controller`） の `Bytes (Read)` / `Bytes (Write)` の差分（300MB 書込で約 354MB 増を確認）。`Statistics` がすべて 0 のドライバがあり、ディスクイメージは `Device Characteristics` で除外する（macmon 方式。実機にマウント中のイメージがなく未確認）。
6. **ネットワーク速度**
   - **`getifaddrs` は使わない**（`ifi_ibytes` は 32bit で、巻き戻りは lo0 で確認。en0 での巻き戻りは未試験。`NET_RT_IFLIST2` も同じ値で、1KiB 単位に切り捨て）。`sysctl {CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFDATA, i, IFDATA_GENERAL}` の `ifmibdata`（64bit、切り捨てなし）の差分を取り、KB/s・MB/s を算出する。
   - **合計に入れるインターフェース**: 名前が `en<数字>` で、かつ `ifmd_data.ifi_type == IFT_ETHER` のものだけ。理由: `utun*`（VPN）は `en0` と同じ通信を二重に数え、`bridge0` はメンバー（`en*`）と重なり、`awdl0`/`llw0`/`ap1`/`anpi0` は型が ETHER でも内部用のため、型だけでは足りず名前でも絞る。除外分も `interfaces` には載せる。

## 必須機能
1. **ノッチ常駐 UI と美しい描画（Liquid Glass 準拠）**
   - 土台は AppKit の `NSPanel`（ボーダーレス、`.nonactivatingPanel`、`canBecomeKey=false`、全スペース表示）。ウィンドウレベルは `mainMenu+3`（レベル値 27。`mainMenu`=24、`statusBar`=25 より上）。boring.notch は同じ構成（`canBecomeKey=false`、`collectionBehavior` は `[.fullScreenAuxiliary, .stationary, .canJoinAllSpaces, .ignoresCycle]`）で、これを出発点にする。全画面アプリ上・ロック画面での表示は未検証。titled ウィンドウだとメニューバーの下に押し下げられた（確認エージェントの実測）。
   - ノッチ画面の選び方: `NSScreen.main` は内蔵画面とは限らない。`NSScreen.screens` から `auxiliaryTopLeftArea != nil` の画面を選び、`didChangeScreenParametersNotification` で再計算する。ノッチ幅 = `auxiliaryTopRightArea.minX − auxiliaryTopLeftArea.maxX`、高さ = `safeAreaInsets.top`（実測: 幅 185pt、高 32pt、メニューバー 33pt）。`auxiliaryTop*Area` は `NSRect?`（ノッチなしの画面では nil）。
   - **外部ディスプレイ（ノッチなし）時**は、メニューバーアイテム（`NSStatusItem`）または画面上部中央のピル型フローティングパネルへフォールバック。macOS 27 では `NSStatusItem.expandedInterfaceDelegate` が使える（ヘッダーで確認のみ。実行は未確認）。
   - クリックで詳細パネル（ホバーでは開かない）（SwiftUI + `GlassEffectContainer` + Swift Charts）を展開。
   - Liquid Glass は操作層・パネル枠に限定し、数値やグラフのコンテンツ層は二重透過させず可読性（コントラスト比 4.5:1 以上。WCAG 2.x SC 1.4.3 の通常テキスト）を確保する（HIG も「コンテンツ層に使わない」）。
   - 監視アプリ自身の負荷を抑えるため、更新間隔は **0.5〜1.0 秒**に留める。パネルが閉じている間は間隔を伸ばす、`Timer` の tolerance を使う、など（推測。実測で決める）。
   - 常駐とログイン時の起動は `SMAppService.mainApp`（実装済み。2026-12-21、ad-hoc 署名の `~/Applications/SiC Monitor.app` で登録が通り、システムの項目一覧で enabled を確認。設定画面のトグルと `scripts/install.sh` の既定で登録・解除できる。再ビルドで署名が変わったときに外れるかは未確認）。Dock にアイコンを出し、起動時にメインウィンドウを開く通常のアプリ（`LSUIElement` は使わない。2026-12-21 ユーザー決定）。ウィンドウを閉じてもノッチ常駐は続く。
2. **CLI からの起動・操作（コマンド名: `sic`）**
   - `sic`: ターミナル上でライブ表示（`--json` で JSON 出力対応）。
   - `sic gui` / `sic open`: ノッチ常駐 GUI アプリ（`SiC Monitor.app`）を起動・フォーカス（bundle ID で探す）。
   - `sic alert`: 閾値監視。**素の CLI では通知を出せない**（`UNUserNotificationCenter.current()` が例外で異常終了）。.app 内の実行ファイルなら、Cask 同様のシンボリックリンク経由でも `current()` は例外にならなかった（bundle ID は nil。通知が届くかは未確認）。**決定（2026-12-21）: (a) GUI アプリが監視と通知を行い、`sic alert` は閾値の設定とオン/オフの操作だけにする。** 検討した他案: (b) CLI は前面で動かし、標準出力と終了コードで知らせる、(c) `SMAppService.agent`（ヘッダーで存在確認のみ）でアプリ内の実行ファイルを常駐させる。
3. **閾値超過時の通知**
   - `UserNotifications`（`UNUserNotificationCenter`）を使う。**.app の中のプロセスからだけ**（通知は GUI アプリ側で出す）。.app 内に置けば `current()` は取れる（ad-hoc 署名で確認）。通知が実際に届くかと、権限ダイアログの挙動は未確認。
   - スパム防止のため、**継続時間（例: 10秒連続で超過）** と **クールダウン（例: 通知後5分間は再通知しない）** の仕組みを入れる。数値は仮（ユーザーが決める）。

## 開発の最初のステップ（まずはここから着手）
1. `Package.swift`（`swift-tools-version: 6.4`、`.macOS(.v27)`、Swift 6 言語モード）を作成し、`SiCCore` と `sic` の最小構成を組む。
2. `sudo` なしで各メトリクスを手元の M4 MacBook Pro で CLI 上に出す。**最初に ANE（CLPC の再現。Energy Model が止まっていて、最もリスクが高い）**、続けて GPU、ディスク速度、ネットワーク（IFMIB）、CPU（P/E 判定）。
3. スパイク（捨てるコード）: (1) .app への `sic` 同梱と Cask `binary` 経由の実行、(2) .app からの通知の到達、(3) ノッチ NSPanel（全画面アプリ上、ロック画面、macOS 27）。
4. 取得データ構造（`SystemSnapshot`）が固まった後、Xcode で SwiftUI / AppKit のノッチ常駐 GUI ターゲットを追加する。
