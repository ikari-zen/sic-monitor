#!/bin/zsh
# SiC Monitor.app を ~/Applications に入れる（ビルド → コピー → 起動中のアプリを入れ替え → 起動）。何度実行してもよい。
# 使い方: scripts/install.sh [--link-sic] [--no-launch] [--no-login-item]
#   既定で、ログイン時の自動起動も登録する（システム設定の「ログイン項目」に出る。設定画面のトグルでも外せる）。
#   --no-login-item  ログイン項目を登録しない（すでに登録済みのものは変えない）
#   --link-sic   ~/.local/bin/sic に、アプリ内の sic へのシンボリックリンクを作る（PATH に ~/.local/bin が要る）
#   --no-launch  入れ替えたあとに起動しない
set -euo pipefail

ROOT="${0:A:h:h}"
APP_NAME="SiC Monitor"
DEST_DIR="$HOME/Applications"
DEST="$DEST_DIR/$APP_NAME.app"
LINK_SIC=0
LAUNCH=1
LOGIN_ITEM=1
for arg in "$@"; do
    case "$arg" in
        --link-sic) LINK_SIC=1 ;;
        --no-launch) LAUNCH=0 ;;
        --no-login-item) LOGIN_ITEM=0 ;;
        *) echo "error: 不明な引数: $arg" >&2; exit 64 ;;
    esac
done

"$ROOT/scripts/bundle.sh"
SRC="$ROOT/build/$APP_NAME.app"
[[ -d "$SRC" ]] || { echo "error: $SRC がない" >&2; exit 1; }

# 起動中なら止める（実行ファイル名が完全一致のプロセスだけ。SIGTERM）。
if pgrep -x "$APP_NAME" >/dev/null; then
    echo "==> 起動中の $APP_NAME を終了"
    pkill -x "$APP_NAME" || true
    for _ in {1..20}; do pgrep -x "$APP_NAME" >/dev/null || break; sleep 0.25; done
fi

echo "==> $DEST"
mkdir -p "$DEST_DIR"
rm -rf "$DEST"
ditto "$SRC" "$DEST"
codesign --verify --deep --strict "$DEST"

if [[ "$LINK_SIC" -eq 1 ]]; then
    mkdir -p "$HOME/.local/bin"
    ln -sfn "$DEST/Contents/MacOS/sic" "$HOME/.local/bin/sic"
    echo "==> ~/.local/bin/sic -> $DEST/Contents/MacOS/sic"
    case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) echo "注意: ~/.local/bin が PATH にありません" ;; esac
fi

if [[ "$LAUNCH" -eq 1 ]]; then
    if [[ "$LOGIN_ITEM" -eq 1 ]]; then open "$DEST" --args --enable-login-item; else open "$DEST"; fi
    echo "==> 起動しました"
fi
echo "done: $DEST"
