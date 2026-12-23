# yatate

chezmoi + tomei で開発環境（dotfiles とツール）を管理するリポジトリ。

## 基本理念

- **TDD**: テストを先に書く。CI で検証できない変更は入れない
- **宣言的**: 手順ではなく望ましい状態を記述する（tomei CUE マニフェスト、chezmoi テンプレート）
- **冪等**: 何度実行しても同じ結果になる。`chezmoi apply` と `tomei apply` は繰り返し安全

## ディレクトリ構成

- `dot_config/` - `~/.config` に置く設定
  - `tomei/` - tomei CUE マニフェスト（ツール定義）
  - `fish/` - fish shell 設定テンプレート
- `dot_claude/` - `~/.claude` に置く Claude Code の設定（settings.json の一部、hooks、rules）
- `dot_gemini/` - `~/.gemini` に置く Antigravity CLI (`agy`) の設定（settings.json の一部、hooks.json、rules）
- `.agents/` - yatate リポジトリ用の Antigravity ワークスペースガード（hooks.json、hooks/）
- `dot_local/`, `dot_ssh/`, `dot_bashrc` - `~/.local`, `~/.ssh`, `~/.bashrc` に置くもの
- `.chezmoiscripts/` - chezmoi apply で実行するスクリプト（tomei のインストールと apply など）
- `scripts/` - テストと補助のスクリプト
- `testdata/` - テスト用 age 鍵の公開鍵
- `.github/` - GitHub Actions ワークフロー・Dependabot 設定
- `Dockerfile` - テスト用 Ubuntu コンテナ（chezmoi 入り）
- `Makefile` - ローカル開発: build, run, test, test-encrypt, shell, clean, install, install-full, update

## ワークフロー

- **コミットはユーザーの指示があるまで行わない**
- ローカルで `tomei apply`, `tomei init`, `chezmoi apply`, `chezmoi init` を実行しない
- テストはコンテナ内（`make test`）で行う

## コードスタイル

- JSON / YAML: インデント 2 スペース
- 言語: CUE, Fish shell, Bash, Lua, YAML

## よく使うコマンド

```sh
# tomei: 手動デバッグ時のみ。通常の bootstrap (`make install` / `make install-full`)
# では scripts/tomei-apply.sh が --system を付ける（macOS の CI だけは付けない）ため不要
tomei plan --system .
tomei apply --system .
```

## CI/CD

- `yatate.yml`: validate（すべての変更で走る）
- `test.yml`: test（matrix: container/native × arch）。`dot_claude/`・`.claude/`・`dot_gemini/`・`.agents/`・`docs/`・`*.md`・validate だけが使うテストスクリプトのみの変更では走らない
- Dependabot: GitHub Actions の自動更新（週次、PR 集約）

## yatate テスト

```sh
make build         # テスト用 Docker イメージをビルド
make test          # コンテナ内で chezmoi apply し、置かれたファイルとツールを確かめる
make test-encrypt  # 上に加え、暗号化ファイルの復号まで確かめる
make shell         # デバッグ用にコンテナへ入る
make run           # fish シェルでコンテナ起動
make clean         # イメージ削除
```
