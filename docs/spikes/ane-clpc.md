# スパイク: ANE の電力を CLPC から sudo なしで取る

日付: 2026-12-21。実機: M4 MacBook Pro（AppleCLPC の CFBundleIdentifier = `com.apple.driver.AppleT8132CLPC`）、macOS 27.3、Swift 6.4.4。sudo は使っていない。

## 結論
**動いた。** AppleCLPC の `CLPC / Energy Counters` を ID 直指定で購読すると、sudo なしで ANE のエネルギーカウンタが更新される。待機時は 0〜10mW、Vision 実行中は約 0.8〜1.1W。

## 確かめたこと（実測）

### 1. カタログからは見えない
- `IOReportCopyChannelsInGroup("CLPC", "Energy Counters", 0, 0, 0)` → **nil**。
- `IOReportCopyChannelsInGroup("CLPC", nil, 0, 0, 0)` → **nil**。
- 比較: `IOReportCopyChannelsInGroup("Energy Model", nil, …)` → 175 チャンネル。
- レビューの「0 件で再現できない」はこの事実と合う。カタログ経由では取れず、**ID を直に指定したときだけ**取れる。

### 2. ID 直指定の購読
- チャンネルの辞書を自分で作る: `DriverID` = AppleCLPC の IORegistry エントリ ID、`DriverName` = `AppleCLPC`、`IOReportGroupName` = `CLPC`、`IOReportSubGroupName` = `Energy Counters`、`IOReportChannelInfo.IOReportChannelUnit` = `(3<<56)|(118<<32)`（nJ）、`LegendChannel` = `[reportID, 1|(2<<16)|(1<<32), 名前]`。
- reportID = `(index << 32) | key`。M4 の ANE は index 24 / key `0x1FF4A9EC`、Package Energy は index 9 / key `0x6AB990D0`（macmon `src/clpc.rs` の値。macOS 27.2 から生成とある）。
- `IOReportCreateSubscription` は成功。`IOReportCreateSamples` → `IOReportCreateSamplesDelta` → `IOReportSimpleGetIntegerValue(ch, 0)` で差分が取れる。

### 3. 値の変化（1 秒ごと、`ANECollector` を通した結果）
Vision（`VNClassifyImageRequest` + `VNGenerateImageFeaturePrintRequest` を 512px の画像に繰り返す）を 3 秒目から 4 秒間実行した。

| 秒 | activity | ANE 電力 | H11ANEIn CurrentPowerState |
|---|---|---|---|
| 0 | idle | nil（基準） | 0 |
| 1–2 | idle | 0.000W | 0 |
| 3 | active | 0.055W | 1 |
| 4–6 | active | 1.049–1.064W | 1 |
| 7 | active | 0.692W | 1 |
| 8–9 | idle | 0.008W | **1** |

前回の確認エージェントのスクリプト（同じ ID）でも、待機 8〜10mW、Vision 中 0.82〜1.06W を再現した（1 本目の報告の「約 1.6W」とは負荷の内容が違う可能性がある。未確認）。

### 4. 単位（nJ）の裏付け
- 購読時に自分で nJ を指定しているので、`IOReportChannelGetUnitLabel` が `nJ` を返すのは自己申告にすぎない。
- そこで、同じ購読に `Energy Model` グループ（システムのカタログ。GPU Energy の単位ラベルは `nJ`）を混ぜて、CLPC の `GPU Energy`（ID 指定）と比べた。1 秒あたり 73,212,835 vs 73,723,424、56,479,938 vs 56,056,258 など、**1% 以内で一致**。CLPC のカウンタは nJ と見てよい（GPU で確認。ANE は同じ表の同じ形式なので同じと推定）。

### 5. ID が合わないときの挙動
- 存在しない key（index 24 / `0x12345678`）を混ぜて購読 → 購読は成功し、購読済みチャンネル数にも数えられるが、**サンプルの中からは黙って落ちる**（エラーにならない）。
- そのため実装では「ANE の名前のチャンネルがサンプルにあるか」で ID の不一致を検出する。
- さらに Package Energy の差分が 0 以下なら「カウンタが更新されていない」と見なす（チップ全体の電力が 0 になることはないはず、は推測）。

### 6. H11ANEIn の電源状態
- `IOServiceMatching("H11ANEIn")` の `IOPowerManagement` = `{DevicePowerState, CurrentPowerState, CapabilityFlags, MaxPowerState=1}`。sudo なしで読める。
- 負荷中は 1、待機時は 0。ただし**負荷が終わってもしばらく 1 のまま**（電力は 8mW）。稼働の判定は、電力が取れるときは電力で行い、電源状態は取れないときの代わりにだけ使う。

## 実装の方針（このスパイクの結果から）
- `CLPCANEPowerProvider`: 上の購読。差分 × 単位（J）÷ 経過時間（`ContinuousClock`）= W。最初の `sample()` は基準だけ（`powerWatts = nil`、`source = .clpc`）。
- `UnavailableANEPowerProvider`: AppleCLPC が無い、ID 表が無い（AppleT8132CLPC / macOS 27 以外）、購読に失敗、のとき。
- active の閾値は 0.05W（**仮の値**。上の待機時 0〜10mW と負荷時 0.7W 以上の間）。

## 未確認・推測
- macOS 27.4 以降や 28 で ID が変わるか（変わったら上の検出で `.unavailable` になる想定。実際の壊れ方は未確認）。ID 表は macOS 27 だけに限定している。
- Package Energy が待機時に 0 にならないこと（今回は常に 24W 前後。ほかのビルドで CPU 負荷が高かった。待機時の値は未測定）。
- 長時間（数時間）の購読でカウンタの巻き戻りやリークが無いか。
- `@_silgen_name` での宣言は、引数がポインタと整数だけなので C の呼び出し規約と一致して動いている。Swift の正式な方法ではない。
- サンドボックス下（将来の .app）で同じ購読が通るか。
