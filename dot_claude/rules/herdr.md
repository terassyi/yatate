# herdr の使い方

herdr（ターミナルのワークスペース管理）の中で動いているとき（`HERDR_ENV=1`）に従う。このセッションのワークスペースは `$HERDR_WORKSPACE_ID`。

## worktree

- worktree は `herdr worktree create` で作る。`git worktree add` で作らない
- worktree は、そのリポジトリのワークスペースに紐付けて作る。herdr はワークスペースからリポジトリを決めるため、別のリポジトリのワークスペースには紐付けられない
- 紐付け先は次の順で決める
  1. このセッションのリポジトリなら `$HERDR_WORKSPACE_ID`
  2. そのリポジトリのワークスペースが 1 つなら、それ: `herdr worktree create --workspace <ID> --branch <ブランチ> --base <起点> --label <短い名前> --no-focus`
  3. 2 つ以上あれば、作る前に候補を示して人に聞く
  4. なければ `herdr worktree create --cwd <リポジトリ> ...` で作ってよい（そのリポジトリのワークスペースも新しくできる）。作ったことを報告する
- そのリポジトリのワークスペースは、`herdr workspace list` で次のどちらかに当たるもの
  - `worktree.repo_root` がそのリポジトリで、`worktree.is_linked_worktree` が false
  - `worktree` がなく、最初のペイン（`herdr pane list`）のディレクトリがそのリポジトリの中にある
- 作る前に、同じ名前のブランチがないかを `git -C <リポジトリ> branch --list <ブランチ>` で確かめる。あると herdr はそれを使い、`--base` は効かない。あれば中身を示して人に聞く
- 作業したいブランチが本体で checkout されていたら、切り替えずに人に伝える
- 消すときは `herdr worktree remove --workspace <その worktree のワークスペース>` を使う

## ワークスペース

- ワークスペースは、頼まれたときに `herdr workspace create --cwd <ディレクトリ> --label <短い名前>` で作る。作ったら報告する
- 自分で作ったもの以外のワークスペース・worktree は閉じない・消さない
- 新しいペインで claude のセッションを起動するときは、同じワークスペースに、人が使うシェルのタブも開く: `herdr tab create --workspace <ID> --cwd <そのディレクトリ> --label shell --no-focus`

## hook

`~/.claude/hooks/herdr-guard.sh` が、上の規則に反する `git worktree add` と `herdr worktree` のコマンド、`--cwd` のない `herdr workspace create` を止める。ワークスペースが 2 つ以上あるリポジトリへの紐付けと、ワークスペースがあるリポジトリへのワークスペースの作成では、止めずに確認の画面を出す。
