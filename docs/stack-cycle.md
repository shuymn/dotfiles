# stack の cycle の結果ファイル

`scripts/stack-cycle`（launchd の `stack-cycle` ジョブ、`nix/home/profiles/dev.nix`）が `~/.local/state/stack/cycle/` に書き、statusline（`home/dot_claude/executable_statusline.sh.tmpl` の `comp_cycle`）と人間が読む。このディレクトリは stack の状態ルートの下にあるが、stack は何も書かず、ファイルと形式はこのリポジトリが持つ（`shuymn/stack` の `docs/design/cli-config.md`「File locations」）。cycle の拡張は `shuymn/stack` の `docs/design/cycle.md`、`observe/latest.json` は `docs/design/observe.md`「`latest.json`」にある。テストは `tests/test_stack_cycle.py` と `tests/test_statusline.py`。

## 有効な実行

ジョブは `stack run cycle --ext observe`、`stack run cycle --ext jev-classify`、`stack run cycle --ext improve` の順に走らせ、observe と improve が次をすべて満たすときだけ有効とする。

- 2 回とも終了コード 0 で、`stage` が `cycle`、`status` が `pass` か `warn` の JSON オブジェクトを 1 つだけ出す。
- その `results` は呼んだ拡張の結果 1 件だけで、その拡張自身が答えたもの（`error` が空、`status` が `pass` か `warn`、`findings` が配列）。
- observe に `latest-not-written` の finding が無く、`observe/latest.json` の `version` が 1 で `window.until` がジョブの開始時刻以降。
- jev-classify と improve は有効な observe の後にだけ走る。jev-classify は improve の前に走るので、その週の報告は improve の結果に左右されない（`shuymn/stack` の `docs/design/jev-classify.md`「Cycle wiring expectation」）。

jev-classify の結果は実行の成否に関わらない。自身が答えた結果はそのまま、`PATH` に無ければ `skipped` に入れ、終了コード 0 以外や形の崩れた出力は `error` が `invalid output`、core が合成したエラーはその文の `warn` の結果にして合わせる。

それ以外（例: stack の終了コード 2、`PATH` に無い拡張が `skipped` に入る、拡張のクラッシュ、古い `latest.json`）は失敗で、ジョブは終了コード 2 で終わる。

## ファイル

| ファイル | 書く時 | 中身 |
|---|---|---|
| `last.json` | 有効な実行の後だけ、一時ファイルからの rename で置き換える | 結果を合わせた `cycle` オブジェクト 1 つ: `stage` は `cycle`、`status` はどれかが `warn` なら `warn`、他は `pass`、`results` は observe、jev-classify、improve の順、`skipped` は jev-classify が無いときだけそれを持つ。提案の本文は `jq -r '.results[].context'` で読む |
| `last-error` | 失敗した実行で、一時ファイルからの rename で置き換える。有効な実行で消す | 1 行目に UTC の時刻（`YYYY-MM-DDTHH:MM:SSZ`）、2 行目に理由 |

失敗しても前回の `last.json` は残る。ラッパーを走らせるのはジョブだけなので、`last-error` があれば最新の実行が失敗したことを表し、時刻を比べる必要はない。

## statusline の表示

人間の対応が要るときだけ赤で出す。`pass` で新しく、`last-error` が無ければ何も出さない。

- `last.json` が無い: `last-error` があれば `cycle ✗`、Home Manager の `stack-cycle` の plist があれば `cycle never`（ジョブは入っているが有効な実行がまだ無い）、どちらも無ければ何も出さない（cycle を設定していない）。
- `last.json` が JSON として読めない、`.status` が空でない文字列でない、または `.results` が配列でない: `cycle ?` だけを出す（`✗` や `stale` は足さない）。
- `.status` が `pass` 以外: `cycle <status> <N>`。`N` は `.results` 全体の `findings` の件数で、変更の数ではない（observe は `replay-change` を最大 20 件しか並べず、総数は `context` にある）。
- `last-error` がある: `✗` を足す（表示中の結果は前回の有効な実行のもの）。
- `last.json` の mtime が 36 時間より古い: `stale <日数>d` を足す（`pass` なら単独で出す）。

## hiden と stack の連携仕様（正本参照）

実行時の `hiden` には内部の仕組みや外部設計書の節番号を書かず、保守時の参照正本をここに集約する。

- キットの配置（`[kit].root/<名前>/`）: `shuymn/stack` の `docs/design/kits.md`「Kit」。`briefs/` と `reviews/` は任意の置き場で、stack は読まない。
- `attention/items.json` の形式・タグと `bin/board`: `shuymn/stack` の `docs/design/kits.md`「Kit context」（`orchestrator` と `all` の項目を stack がコンテキストへ戻す。`worker` の項目は指示書へ本文で貼る）。
- `active-references.txt` の形式、読めるパス、マーカーと上限: `shuymn/stack` の `docs/design/compaction.md`「Active references」。
- `stack kit open` と compaction 後に注入される内容: `shuymn/stack` の `docs/design/compaction.md`「Entry points compared」。
- `stack pr merge` の `audit due (…): run steward on kit <slug>` 行の意味とディレクトリ解決: `shuymn/stack` の `docs/design/audit-due.md`「The due line」。
- `stack-observe` が見逃しとして数える台帳の行書式: `shuymn/stack` の `docs/design/observe.md`「Sources」の review ledgers。
