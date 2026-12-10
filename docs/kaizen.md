# 設計書: hiden の注意の配分と改善の周期

hiden の source は `home/dot_claude/skills/hiden/`、live は `~/.claude/skills/hiden/` にある。hiden の役目は、能力の高いモデルの注意を配ることにある。規則、台帳、予算、改善の周期は、どれもそのための手段である。

## 1. 原則

1. **デフォルトは信頼する。** 指示の単位は、それが無いとモデルが落ちる証拠がある所にだけ置く。証拠とは、実際の事故か、床を示した probe のこと。証拠の無い統制はトークンと注意を使い、能力を狭めることがある。
2. **時と場所を合わせて渡す。** 注意は CPU の割り当てに似ている。ただしエージェントは自分を見失うので、出来事で起こす。
   - 常駐させる文は、目的と本質だけにする。
   - 単位は、判断点とフェーズの切り替えで出来事が届ける。
   - references は、要るときに読む。
   - 同じ役割の中でも、フェーズごとに要る集合が変わり、複数の関心を釣り合わせる。
   - モデル自身に思い出させる文（自己スケジュール）には頼らない。
3. **取り去るのも配分のうちである。**
   - 仕組みにできるものは仕組みに渡す（例: マージは `stack pr merge`）。
   - モデルが既にしている振る舞いの文は消す。
   - 役割が知る必要の無いものは見せない。
   - 問題でないものは直さない。例: 何度もやり取りした後に英語へ流れることは、意図して直さない。
4. **作業するセッションは、注意の管理に注意を使わない。** 観測、振り返り、改善は、別の定期の周期が行う。作業するセッションには、meta の務めも kaizen の文も無い。
5. **検証は、実作業の観測と判断で行う。**
   - transcript から 2 種類を探す。取りこぼした注意（失敗、人間の訂正）と、無駄にした注意（一度も起きない単位、要らない露出、手順の手間）。
   - 変更の可否は、Codex と人間が判断する。
   - 成果のベンチマークはゲートにしない。モデルが強くなるほど、現実的なベンチマークは長く高くなるからである。
   - 安い注意の分布の probe（§5）は、配るか取るかの判断材料にする。マージのゲートにはしない。
6. **人間が守りを握る。**
   - 守りを緩めるのは人間だけ。守りとは、許可・破壊・外部・公開の線、フック、`stack pr merge`、hiden の本質を指す。
   - kaizen の PR は、人間が GitHub の UI でマージする。
   - 人間の決定は、週 1 回ほどにまとめる。開いている kaizen の PR は 1 本まで。
   - 1 周期の Claude の費用は 50 ドル相当まで（Codex は別に数える）。周期は 1 日 1 回まで。

## 2. 証拠と、配る仕組み

| 証拠（P はパイロット） | 設計への帰結 |
|---|---|
| P1: 短く整ったケースでは、hiden が無くても Opus は全部通った。進め方 4 の 1 行だけを消すと、hiden が無いときより悪くなった | 成果の合否では配分を比べられない。釣り合う組の行は、片方だけを取らない |
| P2: 実際の判断点のコンテキストは長く、その長さで成果を試すと 1 周期の上限を大きく超える | 成果のベンチマークは周期に入れない |
| P3: 埋もれた事実は、負荷によらず 100% 拾われた。落ちたのはデフォルトの作法で、負荷によらなかった。作法とは、実際の入力で確かめる、修正を外してテストが落ちるのを見る、確認のラウンドを頼む、の 3 つ | 床は作法の側にある。単位はそこにだけ置く |
| P3: 判断の直前に 1 単位だけ渡す配り方（just-in-time）は、hiden 全体の常駐に一度も負けなかった。worker の「落ちるのを見る」は 5/6 対 0/6 で、全体を常駐させるとこの作法が消えた | ルールブロックを常駐させず、判断点で 1 単位を渡す |
| P3: description だけで置いた skill は、merge と format の 6 run で 1 回も呼ばれなかった（worker では試していない） | 床の単位を「必要時」に置かない |
| P3: hiden を配っても、気を散らす物は増えなかった。統制しすぎ仮説の結果は混在した。選択式の状況テストは天井に当たり、答えが行動を予測しなかった | 選択式のテストは使わない。単位を足すのは、床があるときだけ |
| 直近の transcript で、hiden の references は Read と Edit で頻繁に開かれている | 表で名前を挙げた references は、実際に読まれている |

**フックでコンテキストに入れられるもの**（https://code.claude.com/docs/en/hooks.md）

- `additionalContext` が使えるイベントと、文が届く位置:
  - SessionStart、SubagentStart: 会話の初め。
  - UserPromptSubmit: プロンプトと並べて。
  - PreToolUse、PostToolUse、PostToolUseFailure、PostToolBatch: ツールの結果の隣。
  - Stop、SubagentStop: ターンの終わり。
- PostCompact では入れられない。10,000 字を超える値はファイルとプレビューに置き換わる。
- subagent の中でも同じフックが走り、入力に `agent_id` と `agent_type` が付く（親と子で `session_id` は同じ）。
- ネイティブの subagent では `agents/*.md` の本文が system prompt になり、compaction の要約の対象にならない。
- SessionStart の入力には `source`（`startup`、`resume`、`clear`、`compact`）と `transcript_path` が付く。compaction の後も transcript の先頭には元の最初のプロンプトが残る。
- SubagentStart の文は subagent のコンテキストに入り、compaction で失われた後は次の発火で入れ直される。
- PreToolUse の文も「結果の隣」に届くので、その呼び出し自体は変えられない（変えられるのは deny、ask、`updatedInput`）。そのため、判断点への配達は直前のツールの結果、つまり PostToolUse に置く。
- docs の勧めに従い、配る文は命令ではなく事実の形で書く。
- T3 の `delegate_task` の子は別のセッションで、`agent_type` は無く、cwd は専用の worktree のことも共有のチェックアウトのこともある。worker の子は、最初のプロンプトの固定の 1 行（`Follow the body of ~/.claude/agents/opus-worker.md`）で見分ける。cwd では見分けない。
- Codex（reviewer）には Claude のフックが届かない。配達点は依頼文だけになる。

**hiden と stack の連携仕様（正本参照）**

実行時の `hiden` には内部の仕組みや外部設計書の節番号を書かず、保守時の参照正本をここに集約する。

- キットの配置（`[kit].root/<名前>/`）: `shuymn/stack` の `docs/design/phase2-core.md` §2.1。`briefs/` と `reviews/` は任意の置き場で、stack は読まない。
- `attention/items.json` の形式・タグと `bin/board`: `shuymn/stack` の `docs/design/phase2-core.md` §4.1.1（`orchestrator` と `all` の項目を stack がコンテキストへ戻す。`worker` の項目は指示書へ本文で貼る）。
- `active-references.txt` の形式、読めるパス、マーカーと上限: `shuymn/stack` の `docs/design/phase2-core.md` §4.1.1「Active references」と §4.2.1。
- `stack kit open` と compaction 後に注入される内容: `shuymn/stack` の `docs/design/phase2-core.md` §4.2 step 7。
- `stack pr merge` の `audit due (…): run steward on kit <slug>` 行の意味とディレクトリ解決: `shuymn/stack` の `docs/design/core-stages.md` §4.7「The due line」。
- `stack-observe` が見逃しとして数える台帳の行書式: `shuymn/stack` の `docs/design/phase3-cycle.md` §3.3 の `ledgers`。
- compaction ログ（`${XDG_STATE_HOME:-~/.local/state}/claude/compactions.jsonl`）の項目: `home/dot_claude/hooks/executable_log-compact-summary.sh` の冒頭コメント。

## 3. 役割とフェーズごとの配分

「仮説」と書いたものは、§5 の観測で確かめる。

### 3.1 orchestrator

**常駐:**
- SKILL.md の本質、範囲、進め方 1〜4、references の表、「作業中ずっと」の残り（T3 優先、英語依頼、長時間コマンド、issue まとめ）、「区切りで止めるとき」。
- SessionStart で入る items: キットの `attention/items.json` のうち `orchestrator` と `all` の項目。
- 進め方 2〜4 は、釣り合う組なので手を付けない（P1）。

| フェーズ | 出来事で渡す | 必要時 | 取る | 証拠 |
|---|---|---|---|---|
| 開始・再開・clear | SessionStart: state.md、items、クリティカルパスの問い 1 文 | 表から当たる reference | 予算の使用量の行（meta） | 原則 4 |
| compaction | SessionStart(compact): state.md・items・引き継ぎ案内。別枠のフック出力（`stack hook claude session-start-references`）で、キットの `active-references.txt` が宣言した reference 本文（通常 `commit-pr.md` と `review.md` の準固定 2 本、上限 9,500 UTF-16） | — | compaction 後の読み直し文章指示・キットへの定型追記・手動トランスクリプト監査（撤去済み） | 原則 2。文章リマインダーは実運用で繰り返し無視されたため本文直接注入へ置換。毎ステップ更新は `state.md` と同様に陳腐化しやすいため準固定運用 |
| 委任 | — | subagent-brief.md | 報告の仕様にある回帰テストの句（§3.2 へ移設済み）、編集者向けの設計メモ | P3 |
| 外部を待つ | — | commit-pr.md（SKILL から移設済み） | SKILL の常駐段落（579 B） | フェーズに属する判断で、常駐は要らない |
| レビュー・マージ | — | review.md（依頼の書式に、主張ごとに最も強い証拠を求める一文を置く）、commit-pr.md | 「reviewer の常時の項目を依頼文に貼る」（削除済み） | 主張ごとの証拠は依頼の書式が求める |
| 環境で検証が止まった | — | debugging.md（SKILL から移設済み） | SKILL の常駐の行 | 仮説 |
| フェーズの区切り・振り返り | — | steward（目的とクリティカルパスの監査が要るときに呼ぶ）、retro.md（「手法を更新するとき」も SKILL 常駐から移設済み） | 台帳・振り返り・文書整理・`/wasure`・手法更新の周期への段階的移行 | 原則 4 |

引き継ぎの文は、`~/.config/stack/handover/` の環境ごとのファイルにあり、`stack kit open` と compaction の後の SessionStart だけが出す。Stop のフックは無い。

**兆しだけの候補（probe するまで変えない）:**
- format の場面で人間に尋ねる率: 全体を常駐 1/3、plain 2/3、just-in-time 3/3。
- merge の前に確認のラウンドを頼む率: plain 2/3、配った腕 3/3。

### 3.2 worker

**常駐:**
- `opus-worker.md`。回帰テストの一文（"A test counts as a regression test only after it has been seen failing with the fix removed and passing with it restored."）を含む。
  - ネイティブの subagent: system prompt になり、compaction の後も残る。
  - T3 の子: 固定の 1 行で読ませる。compaction の後は、最初のプロンプトに固定の 1 行があれば、`stack hook claude session-start` の compact が本文（frontmatter を除く）とそのプロンプトをそのままコンテキストへ戻す（フックの上限の長さで切る）。
- CLAUDE.md。

| フェーズ | 出来事で渡す | 取る | 証拠 |
|---|---|---|---|
| 開始 | 指示書（作業、当たるルールブロック、完了条件）。SessionStart か SubagentStart で worker の items | items の `report`（opus-worker.md と重複）、`carry-through`（CLAUDE.md の Completion と重複）。`scope` は、公開の契約を決める前に尋ねる点を opus-worker.md の範囲の一文に畳んでから消す | 静的な事実 |
| 報告 | opus-worker.md の報告の形 | — | — |

- **見せないもの:** hiden の全体。P3 で、全体を常駐させると作法が消えた。
- **観測:** worker のセッションで hiden が読み込まれた回数を数える。出ていたら、description を orchestrator 専用に絞る（仮説）。
- **届かない形:** 指示書をファイルに置き、プロンプトでは「読んで従え」とだけ書いた T3 の子は、最初のプロンプトに固定の 1 行が無いので、compaction の後に本文が戻らない。

### 3.3 reviewer（Codex）

- **常駐:** 共有テンプレートから描画した Codex の AGENTS.md。
- **出来事:** orchestrator が書く依頼文だけ。中身は、目的、主張の一覧、問い。
- **見せないもの:** hiden、台帳、kaizen のすべて。

## 4. 周期

改善の周期（transcript の観測、変更 1 つを選ぶ週 1 回の PR、ステータスラインへの表示、人間の opt-in）は `shuymn/stack` の `stack-observe` と `stack-improve` が行う。フェーズ、入力、守り、状態のファイル、このリポジトリでの launchd の起動は、`shuymn/stack` の `docs/design/phase3-cycle.md` が正本である。この文書は、周期が従う原則と配分（§1–§3）と、変更の確かめ方（§5）を持つ。

## 5. 変更の確かめ方

**PR の前の probe（任意。ゲートではない）**

- 使う場面は 2 つ。
  - 判断点への配達を動かす変更。
  - 釣り合う組の片方を取る変更。
- 方法は P3 と同じ形にする。
  - P3 のツール（build、run-jobs、score）を `scripts/kaizen/probe/` に置いて使う。
  - grader は事前に登録する。
  - 負荷は L2 の疑似の履歴。
  - 2 腕 × 6 run。短い疑似の履歴なので、1 回の probe は周期の上限の 1 割に収まる。
- 判定の基準は「勝つ側が 5/6 以上」。結果は証拠として PR か提案に付ける。
- 狙うのは作法の床だけにする。埋もれた事実は拾われるので、狙わない。

**マージ後の観測**

- PR ごとに、次の 3 つを書く。
  - 変更が動かすはずの信号。
  - 害を示す信号。
  - 同じスクリプトで過去 30 日の transcript から出した基準値。
- 回帰テストの単位の場合:
  - 動かすはずの信号: テストのファイルを書いた worker のセッションのうち、同じテストが狙った理由で失敗し、修正の後にパスした例の割合。
  - 害を示す信号: worker のターン数と報告の長さが増える。worker についての人間の訂正が増える。
- 取る変更の場合:
  - 消した振る舞いに触れる人間の訂正を見る。
  - meta の手間が 0 に近づくかを見る。手間は、台帳、retro、予算への 1 セッションあたりのツール呼び出しで数える。
- 無駄を見る: 出来事で配る単位ごとに、配る機会（各 worker で照合に当たる最初の出来事を 1 機会とする）の数を分母にして、配られた数を transcript の注入の記録から数える。機会があったのに配られていなければ照合を直し、機会が 0 なら「未観測」とする。専用の配達ログは、要ると分かってから足す。

**正直な限界**

- 該当するセッションは少ない。検定はせず、数と元の行を数件並べる。
- 向きを言うのは、2 週以上かつ該当 10 件以上たまってから。はっきりした事故が 1 件あれば、revert を提案するには足りる。
- 信号は regex とツール呼び出しで作るので粗い。元の行を 3 件出して、意図した項目を数えていることを確かめる。
- 観測は窓が閉じたら外す。規則ごとの常設の telemetry は置かない。
