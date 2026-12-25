# SiC Monitor

<img src="Resources/AppIcon-preview.png" width="128" align="right" alt="SiC Monitor のアイコン">

Apple Silicon の Mac 向けの、軽量なネイティブのリソース監視アプリ。MacBook のノッチの両脇に、CPU・GPU・**ANE（Apple Neural Engine）**・メモリ・スワップ・ディスク・ネットワークの状態を、リングゲージと波形で常に表示します。標準の「アクティビティモニタ」では見えない ANE の電力が見られます。

名前は、炭化ケイ素（SiC）の宝石モアサナイトから。Apple Silicon（Si）にちなみ、屈折率の高い透明な石を、Liquid Glass の見た目に重ねています。

- **sudo 不要**。管理者権限なしで動きます。
- ノッチ脇の宝石をクリックすると、詳細パネル（直近 60 秒のグラフ）が開きます。ノッチのない画面では、メニューバーに出ます。
- CLI の `sic` で、ターミナルへのライブ表示、JSON 出力、閾値アラートの設定ができます。
- しきい値を超えた状態が続くと、通知を出します（継続時間とクールダウンつき）。

> **状態: 作者の実機（M4 MacBook Pro、macOS 27.3）で動かすことを優先した、初期のバージョンです。** 配布用のバイナリはありません。**ソースからビルドして使ってください。**

## 動作環境

- Apple Silicon の Mac。動作を確かめたのは **M4 のみ**（macOS 27.3、Xcode 27.3、Swift 6.4）。
- macOS 27 以降（最低 OS）。
- ビルドに Xcode（Swift 6.4 以降）が要ります。

## ビルドとインストール

```sh
git clone https://github.com/ikari-zen/sic-monitor.git
cd sic-monitor

swift build -c release          # ビルドだけ（.build/release/sic ができる）
swift test                      # テスト

scripts/bundle.sh               # build/SiC Monitor.app を組み立てる（sic 同梱、ad-hoc 署名）
scripts/install.sh              # ~/Applications に入れて起動し、ログイン時の自動起動も登録する
scripts/install.sh --link-sic   # さらに ~/.local/bin/sic にリンクを作る（PATH に ~/.local/bin が要る）
```

`install.sh` のオプション: `--no-login-item`（ログイン項目を登録しない）、`--no-launch`（起動しない）。何度でも再実行できます。ログイン時の自動起動は、設定画面（ノッチの右クリックから「設定…」）のトグルでも切り替えられます。

**署名について**: アプリは自分のマシンでビルドした ad-hoc 署名です（Developer ID 署名と公証はしていません）。ビルドし直すと署名が変わるため、通知の許可やログイン項目が外れることがあります。外れたら、`install.sh` を再実行するか、システム設定で許可し直してください。

## 使い方

### アプリ

起動するとノッチの両脇に表示が出ます（既定は CPU と ANE）。設定画面で、CPU・GPU・ANE・メモリ・スワップ・ディスク・ネットワークから表示する項目を選べます。通常のアプリとして Dock にも出て、起動時に詳細のウィンドウが開きます（閉じてもノッチの表示は続きます）。

### `sic`（CLI）

```text
sic                      ターミナルでライブ表示（Ctrl-C で終了）
sic --json               1 秒ごとに 1 行の JSON（JSON Lines）
sic --json --once        2 回サンプリングして 2 回目を 1 行出力
sic --interval <秒>      更新間隔（0.5〜1.0 秒に丸める。既定 1.0）
sic gui | sic open       SiC Monitor.app を起動・前面に出す
sic alert list           アラートのルール一覧（--json 対応）
sic alert enable <id> | disable <id>
sic alert set <id> [--threshold N] [--duration 秒] [--cooldown 秒]
sic alert add <id> --metric <名前> --above|--below --threshold N [--duration 秒] [--cooldown 秒]
sic alert remove <id>
```

アラートの監視と通知は **GUI アプリが行います**（通知は `.app` の中のプロセスからしか出せないため）。`sic alert` は設定ファイルを書き換えるだけで、アプリが数秒以内に読み直します。既定のルール（CPU 90%、GPU 90%、ディスク空き 10GB 未満）は、すべてオフで始まります。

## 何をどう取っているか

| 項目 | 取得方法（すべて sudo 不要） |
|---|---|
| CPU | `host_processor_info` のコア別差分。P/E の判定は IODeviceTree の `cluster-type` |
| GPU | IOKit の `AGXAccelerator` の `PerformanceStatistics`（`Device Utilization %`） |
| **ANE** | IOReport（非公開 API）の AppleCLPC `Energy Counters` を、チャンネル ID を直接指定して購読。電力（W）を稼働強度として表示（% は取れません） |
| メモリ・スワップ | `host_statistics64`（使用量は App＋Wired＋圧縮。アクティビティモニタの「使用メモリ」と同じ式）、`vm.swapusage`、`kern.memorystatus_vm_pressure_level` |
| ディスク | 空き容量は `volumeAvailableCapacityKey`。速度は内蔵 SSD の `IOBlockStorageDriver` の `Statistics` |
| ネットワーク | `sysctl` の `IFMIB_IFDATA`（64bit。`getifaddrs` は 32bit で巻き戻るため使わない）。合計は物理 NIC（`en*`）のみ |

## 制限と注意

- **ANE の電力は、M4 かつ macOS 27 でだけ取れます。** チャンネル ID は公開ツールの解析で得た非公開の値で、チップや OS が変わると使えなくなります。取れないときは「稼働/待機」の表示だけになります（`powermetrics` による代替は未実装）。
- 非公開 API（IOReport）を使うため、**Mac App Store では配布できません**。
- ログイン時の自動起動、通知の到達、全画面アプリ上での表示などは、作者の環境でしか確かめていません。
- ANE ゲージの満量（8 W）は、公開情報（M1・M2 の実測、asitop の固定値）に基づく目安で、M4 では実測していません。

## ドキュメント

- [仕様](docs/sic-monitor_spec.md)
- [仕様の事実確認の記録](docs/spec-review.md)
- [ANE（CLPC）の検証メモ](docs/spikes/ane-clpc.md)

## ライセンス

[MIT](LICENSE)
