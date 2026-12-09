# PaddleOCR Searchable PDF Pipeline

日本語 | [English](README_en.md)

PaddleOCRを利用して、PDF・単一画像・画像フォルダから検索可能PDFとOCR結果のテキスト・JSONデータを一括生成するツールです。ページ画像化、文字認識、PDF生成、圧縮、成果物の保存・検証までを一つのコマンドで実行できます。

特に、横書き活字の表や一覧表を含む文書でのOCR処理をきっかけに開発しました。PaddleOCRの文字認識と位置情報を利用し、表内の文字も検索できるPDFを作ることを重視しています。

> This is an unofficial independent project using PaddleOCR. It is not affiliated with or endorsed by PaddlePaddle.

## このパイプラインの特徴

- **表や一覧表を含む文書のOCR** — 開発時の比較で良好な結果を得たPaddleOCRを利用します。
- **検索可能PDFの自動生成** — ページ画像に認識文字列を透明なUnicodeテキストとして重ね、表・罫線・図版などの見た目を保持します。
- **複数ページの一括処理** — PDF・画像からOCR、PDF結合、検証までを自動化し、明示指定時のみ150dpi圧縮版も生成できます（Ghostscript必須）。
- **OCR結果の保存** — ページ別および統合テキスト、認識文字列・文字領域の座標・信頼度を含むJSON、実行記録をZIPにまとめます。
- **日本語フォントへの対応** — M PLUS 1p と Jigmo / Jigmo2 / Jigmo3 により、認識済みの旧字・異体字・CJK拡張文字をできる限りPDF文字層に収録します。文字認識モデル自体を改良する機能ではありません。
- **検証と長期保全** — 入力の識別情報、実行環境、モデルキャッシュ候補の観測記録を保存し、PDFの抽出テキストとZIPの整合性を検証します。

## なぜPaddleOCRを採用したのか

開発当初、NDL古典OCR-LiteやYomitokuでは通常の本文に有用な結果が得られましたが、横書き活字の文献一覧などの表資料では文字領域や認識結果の扱いが難しい例がありました。そこでMarker、NDL古典OCR-Lite、Yomitoku、PaddleOCRなどを同一資料で比較しました。

2026年6月の231個のMarker TableCellを比較枠とした試験では、次の結果が得られました。

| OCR | Markerとの平均文字列類似度 | 双方に文字があるセルの完全一致率 |
| --- | ---: | ---: |
| PaddleOCR small | 96.1% | 86.8% (158/182) |
| Yomitoku-full | 87.9% | 66.8% (125/187) |
| Yomitoku-lite | 87.1% | 64.7% (121/187) |
| NDL古典OCR-Lite | 77.6% | 62.0% (114/184) |

Markerは正解データではなく、セルへの文字領域の割り当ても結果に影響します。この数値は当時の特定資料・設定での相対比較であり、一般的な認識精度や現行版の性能を保証するものではありません。それでも、対象の表資料ではPaddleOCRの文字認識と座標情報が有力な選択肢であることを示しました。

Markerも認識品質は良好でしたが、当時の環境では処理負荷が大きく、複数ページ処理でMPSメモリ不足も発生しました。Markerで表構造、PaddleOCRで文字認識を行う構成も検討しましたが、検索可能PDFを作る目的にはPaddleOCRの文字列と座標を直接使えば足りると判断し、構成を簡素化しました。

詳しい比較経緯・評価の限界は[開発背景と設計判断](docs/DEVELOPMENT_BACKGROUND.md)と[OCR選定史補遺](docs/OCR_SELECTION_HISTORY_SUPPLEMENT.md)を参照してください。

### その後の実用資料での比較（2026年11〜12月）

採用後、日本語印刷物の会計表で通常のNDLOCR-Lite（古典籍専用版とは別）とPaddleOCRを比較しました。特に、横倒しの予算表を正立させた180dpiの同一画像6枚で、両OCRの金額認識を比較しました。

| 選定した金額記載箇所・入力条件 | NDLOCR-Lite | PaddleOCR |
| --- | ---: | ---: |
| **予算表537箇所・正立後（同一採点規則）** | 62.0% (333/537) | 98.7% (530/537) |
| 同予算表・原版面（同一採点規則） | 65.4% (351/537) | 81.6% (438/537) |
| 決算表215箇所・原版面（別の評価規則） | 70.2% (151/215) | 94.9% (204/215) |

予算表では、過去のPaddleOCRに実投入したPNGと同じSHA-256の正立画像をNDLOCR-Liteへ直接入力しました。同じセル境界内に中心を持つ単一の認識項目を比較し、コンマ・前後空白を除去する以外の救済を行わない評価です。空欄165箇所は4条件とも一致しました。金額と備考が結合した認識から金額を限定的に分離した従来評価では、正立PaddleOCRは537/537箇所で一致しています。

決算表では桁区切りを保持し、限定的な結合分離を含む別の採点規則を使用したため、予算表と合算しません。いずれも原画像を参照したAI校閲値との一致であり、独立した人間の正解データではありません。非ランダムに選定した箇所の位置対応・検出・認識を含む評価で、一般的な文字精度や論理表構造の復元精度を示すものではありません。別の比較では正立後に金額が欠落した反例もあります。

### 資料に応じたOCRの使い分け

11月の一般本文（選定101行・1,959文字）の文字誤り率は、NDLOCR-Lite 0.102%、PaddleOCR 4.543%でした。一般本文、とりわけ日本語の縦書き・多段組を主とする資料では、NDLOCR-Liteなど、認識・読順・文字層配置が対象資料に適した別のOCRツールを優先して検討することを推奨します。

本パイプラインのPDF文字層は、認識文字列を外接矩形に合わせて横方向に配置し、矩形の上端・左端座標順に処理します。縦書き専用の文字配置や段組・読順の精密な復元は行いません。文字認識が正しくても検索位置やコピー順が期待どおりになるとは限りません。

### OCR前の分割・正立と元配置への復元

横倒しの表は、必要に応じてあらかじめ正立させることを推奨します。本文と表が混在する場合には、別途公開している [PDF Workbench](https://github.com/brontelandscape54-ops/pdf-workbench-public) を利用してPDFを領域分割し、コマごとにOCR用回転を指定できます。本文には適したOCRツール、正立した表には本パイプラインを使い分ける方法も考えられます。

PDF Workbenchは外部OCR後の検索可能PDFを元のページ配置・向きへ復元するGUIツールです。複数エンジンを使う場合は利用者が結果PDFを分割時の順序に揃える必要があり、ページ数・順序・正規化した位置関係を変えないことが復元の条件です。自動的な本文・表の意味判別やOCRエンジン選択は行いません。本パイプライン自体にも自動正立・分割機能はありません。複数エンジンを組み合わせた全工程は今回の評価では検証していません。

## 表を含む文書の検索可能PDF化

表内の文字を認識する能力はPaddleOCRによるものです。本ツールでは、その文字列と文字領域の座標を利用してページ画像に透明な文字層を重ねます。表の行・列を復元せずに、罫線や図版を含むページの見た目を保ちながら、認識された文字を検索・コピーできます。

この方式は表の論理構造をExcelやCSVとして復元するものではありません。保存するMarkdownもページごとに認識テキストをまとめたものであり、表や見出しの構造を自動復元するものではありません。また、古典籍・くずし字専用の認識モデルや版面解析機能は提供していません。

## 処理の流れ

```text
PDF / 画像 / 画像フォルダ
→ 巨大PDFページのOCR-safe前処理
→ ページ画像化
→ PaddleOCR
→ ページごとの JSON / TXT
→ TXT / Markdown / JSON / JSONL 結合
→ 日本語フォントの文字単位フォールバック
→ ページごとの検索可能PDF
→ PDF結合
→ 検索テキスト検証
→ 明示指定時のみ150dpi圧縮版PDFを生成（Ghostscript必須）
→ OCR成果物ZIPの検証・保全・中間生成物整理
```

検索可能PDF生成では、実在するTrueTypeフォントを埋め込み、各フォントのcmapを確認して文字ごとに使用フォントを選択します。

## 動作確認環境

**Python版CLIが唯一の正式なOCR実行入口**です。旧Bash実行入口は現行の配布版には含まれません。

- **macOS（Apple Silicon）**: Python 3.10.4で使い捨ての公開候補から仮想環境・フォントを新規構築し、合成画像１ページのOCR、検索可能PDF、Ghostscript圧縮後の文字保持を検証しました。
- **Windows x64（物理Boot Camp環境）**: Python 3.13.15 AMD64でformal fresh public checkoutからPython環境と日本語フォントを新規構築し、日本語パスを含む実資料の `--check` を確認しました。別の使い捨てpublic test checkoutでは、日本語を含む実資料10ページのOCR、検索可能PDF、検証済みZIP、標準の中間生成物整理までend-to-endで確認しました。さらに、モデルcacheなしからの自動モデル取得、`--keep-intermediates`、Ghostscript 10.08.0による実際の150dpi圧縮も確認し、1ページ圧縮試験では圧縮前後616/616文字、保持率1.000でした。
- **2026年11月以降の長期保全仕様**: Apple SiliconおよびIntel Macで実OCRを検証しました。2026年12月7日の公開候補では全71件の回帰テストと、既存環境を利用した日本語画像PDF1ページの実OCRに成功しました。通常版・150dpi版の空白除去後の抽出文字列88文字が一致し、3種類の識別・保全記録のZIP内外一致も確認しました。
- **検証範囲の注意**: 最新の長期保全仕様についてはWindows実機での再検証、完全な新規セットアップによる再検証は未実施です。上記の実OCR試験は動作確認であり、OCR認識精度の定量評価ではありません。
- **未検証**: Linuxでのend-to-end実行、Windows ARM64、ARM上のWindows x64エミュレーション。すべてのPython/OSの組合せでの動作を保証するものではありません。

Python 3.10–3.13、`requirements-paddle.txt` のPaddleOCR / PaddleX / ONNX Runtime、および `requirements-helper.txt` のPDF・画像処理ライブラリを使います。Ghostscriptは圧縮版PDFを作る場合のみ必要です。

## セットアップと実行（Python版・標準入口）

リポジトリをcloneしてから、インストール済みの対応Pythonを明示して実行します。Python環境の作成とフォント取得は**別々の明示的なコマンド**です。既存の正常な環境・フォントは原則再利用し、使用できない既存仮想環境をセットアップスクリプトが無断で置き換えることはありません。初回のOCR実行時にはモデルの取得が必要になる場合があります。

### macOS

```bash
cd "/path/to/paddleocr-searchable-pdf-pipeline"
python3 tools/setup_python_envs.py --check
python3 tools/setup_python_envs.py --install-envs
python3 tools/setup_fonts.py --install-fonts
.venv/bin/python paddleocr_cli.py "/path/to/input.pdf" --check
.venv/bin/python paddleocr_cli.py "/path/to/input.pdf" my_new_job 180
```

`python3` がPython 3.10–3.13を指すことを確認してください。上の `--check` はジョブを作らず入力・実行環境・フォントを検査します。最後の `180` は描画DPIで、ジョブ名・DPIを省略することもできます。

### Windows x64（PowerShell）

Python 3.10–3.13の**x64版**を事前に導入してください。次は検証に用いたPython 3.13の呼び出し例です。別バージョンを使う場合は `py -V:3.13` をその版に合わせて変更します。

```powershell
Set-Location "C:\path\to\paddleocr-searchable-pdf-pipeline"
py -V:3.13 tools/setup_python_envs.py --check
py -V:3.13 tools/setup_python_envs.py --install-envs
py -V:3.13 tools/setup_fonts.py --install-fonts
& ".\.venv\Scripts\python.exe" ".\paddleocr_cli.py" "C:\path\to\input.pdf" --check
& ".\.venv\Scripts\python.exe" ".\paddleocr_cli.py" "C:\path\to\input.pdf" "my_new_job" 180
```

検証したWindows x64実機では、ONNX RuntimeのDLL読み込みのためにMicrosoft Visual C++ Redistributable x64が必要でした。Python版CLIは子プロセスの日本語ログをUTF-8で処理するため、PowerShellで文字コード用の環境変数を手動設定する必要はありません。

**Windows ARM64（未検証）:** Windows ARM64上では、ARM64ネイティブ版Pythonではなく、Windows用x64版Python 3.10–3.13と本リポジトリの既存依存関係を利用する構成を検討対象としています。ただし、Windows ARM64上でのx64エミュレーションによる本パイプラインの動作は未検証であり、現時点では対応環境として案内していません。ARM64ネイティブ版Pythonを用いるセットアップは現在の対象外です。

**入力**にはPDF・単一画像・ページ画像のディレクトリを指定できます。Python版CLIは既存ジョブを再開しません。毎回新しいジョブ名を使ってください。

### ２回目以降の実行（初回セットアップ済みの場合）

仮想環境と日本語フォントのセットアップは、通常、OCRのたびに繰り返す必要はありません。新しい入力を処理する場合は、次の実行コマンドだけで開始できます。

macOS（ターミナル）:

```bash
cd "/path/to/paddleocr-searchable-pdf-pipeline"
.venv/bin/python paddleocr_cli.py "/path/to/input.pdf"
```

PDFのパスは、Finderからターミナルへのドラッグ＆ドロップや「パス名をコピー」で入力できます。リポジトリ直下の `.venv` がない既存の開発環境では、必要な依存関係を備えていれば `.venv_paddle/bin/python` をCLIの起動に使うこともできます。その場合も、CLIはOCR用・PDF処理用のPythonを別途選択します。

Windows x64（PowerShell）:

```powershell
Set-Location "C:\path\to\paddleocr-searchable-pdf-pipeline"
.\.venv\Scripts\python.exe .\paddleocr_cli.py "C:\path\to\input.pdf"
```

入力PDFのパスはエクスプローラーの「パスのコピー」で取得して貼り付けられます。環境によってはエクスプローラーからターミナルへのドラッグ＆ドロップでも指定できます。上の実行例ではPython実行ファイルのパスに空白がないため、PowerShellの `&` と引用符を省略できます。別の場所のPythonなど、空白を含む実行ファイルのパスを使う場合は `& "C:\path with spaces\python.exe" ...` の形式にしてください。

job名を省略すると、新しい日時付きjob名が生成されます。正常終了・中断を問わず、再実行には新しいjob名を使用してください。詳細なjob名・DPIの指定は上のセットアップ節の実行例を参照してください。

## 日本語フォントフォールバック

フォントフォールバックは見た目だけの機能ではなく、検索可能PDFのUnicodeテキストレイヤーを成立させるための重要な処理です。

推奨順は次です。

```text
MPLUS1p-Medium.ttf
→ Jigmo.ttf
→ Jigmo2.ttf
→ Jigmo3.ttf
```

OCR文字ごとに各TTFのcmapを調べ、そのUnicodeコードポイントを含む最初のフォントを選択します。

- **M PLUS 1p** — 通常の日本語文字を主に担当
- **Jigmo** — M PLUSにないBMP / Extension A周辺の漢字を補完
- **Jigmo2 / Jigmo3** — Unicode 17.0 / Extension Jまでの補助面CJK文字を補完
- どのフォントにもない文字はunsupportedとして記録・警告

元文字がない場合には、一文字だけのNFKC正規化形も試します。ただし、これは適切な歴史的文字フォントの代替ではありません。

Jigmo移行時には実在する10ページの日本語史料OCRで旧Hanazono構成と比較し、両者とも `M PLUS 7870文字 + fallback 14文字 / 9種 / unsupported 0` で一致しました。また、補助面文字 `U+20000` をJigmo2でPDF化し、pypdfで完全一致抽出でき、GhostscriptでもCMap警告なく解析できることを確認しています。

### フォントの取得・指定

フォント本体はGit履歴には含めません。

推奨フォントは次で取得できます。

```bash
python3 tools/setup_fonts.py --install-fonts
```

ローカルには次のように配置されます。

```text
fonts/
├── MPLUS1p-Medium.ttf
├── Jigmo.ttf
├── Jigmo2.ttf
├── Jigmo3.ttf
└── licenses/
```

配布元・ライセンスについては `THIRD_PARTY_LICENSES.md` を参照してください。

自分でTTFを配置したり、`PADDLE_PDF_FONTS` で明示指定したりすることもできます。

```bash
export PADDLE_PDF_FONTS="$PWD/fonts/MPLUS1p-Medium.ttf:$PWD/fonts/Jigmo.ttf:$PWD/fonts/Jigmo2.ttf:$PWD/fonts/Jigmo3.ttf"
.venv/bin/python paddleocr_cli.py "/path/to/input.pdf"
```

macOS / Linux の一般的なシステムフォント場所も探索します。

```text
~/Library/Fonts
/Library/Fonts
/System/Library/Fonts/Supplemental
~/.local/share/fonts
~/.fonts
/usr/local/share/fonts
/usr/share/fonts
```

`paddle_json_to_searchable_pdf.py` や `tools/report_font_fallbacks.py` を直接使う場合、`--font-path` は優先順に複数回指定できます。1つでも明示指定した場合は、そのフォントだけを使い、自動検出フォントを後から追加しません。`PADDLE_PDF_FONTS` も同じく明示的な優先順として扱います。

利用可能な日本語TTFが見つからない場合は、未知の代替フォントで黙ってPDFを作るのではなくエラーで停止します。

### どのフォントが使われたか確認する

PDF生成時には、登録した各フォントと使用文字数、unsupported文字数を表示します。

標準実行ではページ別JSONはZIPに収録されます。次の監査コマンドを実行する場合は、`--keep-intermediates`を指定したジョブのJSONディレクトリを使います。

```bash
.venv/bin/python tools/report_font_fallbacks.py \
  jobs/<job_name>/paddle_ocr/json
```

Jigmo補助面のPDF経路を単独検証する場合:

```bash
.venv/bin/python tools/validate_jigmo_supplementary.py
```

## 使い方

標準入口は `paddleocr_cli.py` です。macOSでの例:

```bash
.venv/bin/python paddleocr_cli.py "/path/to/input.pdf"
.venv/bin/python paddleocr_cli.py "/path/to/input.pdf" my_new_job 180
```

Windowsでは `& ".\.venv\Scripts\python.exe" ".\paddleocr_cli.py" "C:\path\to\input.pdf" "my_new_job" 180` の形式で実行します。初回の実行前には `--check` で入力と環境を確認できます。

入力にはPDF、単一画像、ページ画像を入れたディレクトリを指定できます。入力文書・処理設定を変える際は新しいジョブ名を使ってください。正常終了後の中間成果物は標準では削除され、OCR結果はZIPに収録されます。

## 出力

Python版CLIの正常終了後、標準では次の構成になります。

```text
jobs/<job_name>/
├── <name>_paddle_ocr_bundle.zip
├── searchable_pdf/
│   ├── <name>_paddleocr_searchable.pdf
│   └── <name>_paddleocr_searchable_small_150dpi.pdf  # --generate-150dpi-pdf 指定時のみ
└── logs/
    ├── finalization_status.log
    └── （工程ログ・timing_summary.log等）
```

ZIPには統合TXT・Markdown・JSON・JSONL、
ページ別compact JSON・TXT、OCR集計表、
実行設定・工程ログ等を収めます。
検索可能PDFはZIPに含めず、その外側に保持します。

標準では通常版PDFだけを生成します。Ghostscriptが導入されていても、150dpi圧縮版は自動生成しません。
通常実行にGhostscriptは不要で、未導入による警告もありません。

圧縮版も必要な場合だけ `--generate-150dpi-pdf` を指定します。
Ghostscriptがない場合はジョブ作成前にエラーになります。

`--no-generate-150dpi-pdf` は標準動作と同じで、既存コマンドとの互換性のため保持します。

Ghostscriptが検出されても圧縮工程自体が失敗した場合は、
ジョブは失敗扱いとなり、中間生成物を保持します。

```bash
.venv/bin/python paddleocr_cli.py "/path/to/input.pdf" required_job 180 --generate-150dpi-pdf
.venv/bin/python paddleocr_cli.py "/path/to/input.pdf" normal_only_job 180 --no-generate-150dpi-pdf
```

標準では、ZIPの検証・公開後に既知の中間生成物、
生成した正規化済みPDFと空の中間ディレクトリを削除します。

中間生成物を調査用に残す場合だけ、
`--keep-intermediates`を指定します。

```bash
.venv/bin/python paddleocr_cli.py "/path/to/input.pdf" inspection_job 180 --keep-intermediates
```

`jobs/`はGit管理外ですが、既存のジョブを一律に削除しないでください。
失敗したジョブの中間生成物やログ、
古い方式で作成したジョブは個別の検証・調査に必要な場合があります。

### 入力識別情報と長期保全

Python版CLIは正常終了・中断を問わず既存jobへの再開を拒否します。同じ入力でも新しいjob名を指定してください。
正常終了したjobのZIPとlogsには以下の記録を保存します。

- `00_input_identity.json`: 元入力と処理条件（従来のversion 1形式）。
- `00_prepared_input_identity.json`: 前処理後の入力、画像フォルダの自然順の頁対応、実投入PNGのSHA-256・寸法・容量、helper環境・pipelineの識別情報。
- `00_ocr_runtime_provenance.json`: OCR用Python・ライブラリversion、前後の既知モデルキャッシュ候補のファイルhash。

キャッシュ候補の記録は、実際にengineがopenした個別ファイルを追跡した証拠ではありません。初期化設定・モデル選択のログと併せて参照してください。hashは工程境界での観測であり、削除された画像・モデル本体を復元するものではありません。画像名の自然順キーが同順位の場合は、曖昧な頁対応を避けるため拒否します。

識別・保全記録には実行環境や入力のローカルパス等も含まれるため、OCR成果物やログを第三者へ共有する際は内容を確認してください。

保存したい正常終了jobはディレクトリごと任意の場所へ移動できます。実入力PDF・画像や分割manifestは別途保全してください。既存jobには遡及適用しません。直接実行する低水準のバッチスクリプトの再処理機能はこのCLI方針の対象外です。

## OCRをやり直す

既存ジョブは正常終了・中断を問わず上書き・再開しません。
同じ入力をもう一度OCRする場合も、新しいジョブ名を指定してください。

```bash
.venv/bin/python paddleocr_cli.py "/path/to/input.pdf" another_job_name 180
```

入力や処理設定を変更する場合も、
必ず別のジョブ名を使用してください。

失敗したジョブについては、ログと最終化ステータスを確認してから
処理方法を判断し、既存の成果物を無断で削除・上書きしないでください。

## 大きすぎるPDFページ

指定DPIで推定25 million pixelsを超えるPDFページは、既定で長辺およそ3400pxになるようOCR前に正規化します。通常サイズのページは変更しません。

macOSで正規化を無効にする場合:

```bash
PADDLE_NORMALIZE_PDF=0 .venv/bin/python paddleocr_cli.py "/path/to/input.pdf"
```

閾値を調整する場合:

```bash
PADDLE_MAX_PIXELS=30000000 PADDLE_TARGET_LONG_EDGE_PX=3800 \
  .venv/bin/python paddleocr_cli.py "/path/to/input.pdf" my_new_job 180
```

Windows PowerShellでは対応する環境変数を `$env:PADDLE_NORMALIZE_PDF = "0"` などの形式で設定します。処理設定を変更する場合、既存ジョブの再利用は行わず新しいジョブ名を使ってください。

## 検証とsmoke test

検索可能PDFの生成後、ページ数と抽出可能な文字を検証し、OCR成果物をZIPに収録して整合性を検査します。150dpi圧縮版PDFは明示指定時のみ生成し、ページ数と抽出テキストの保持を検証します。Ghostscriptがなくても通常版の検索可能PDFは作成できます。

公開版に含まれるPython回帰テストは、**セットアップ後**にmacOSで次のように実行できます。

```bash
.venv/bin/python -m unittest discover -s tests -p 'test_*.py' -v
```

`bash tools/smoke_test_public.sh`は公開ツリーの静的検査を行います。入力ファイルを指定した場合のend-to-endモードはPython版CLIを起動し、ZIP・検索可能PDF・最終化ステータス・中間出力整理も確認します。このシェルスクリプト自体はWindows向けの実行入口ではありません。

## サードパーティソフトウェア

このrepositoryには、PaddleOCR、PaddleX、日本語フォント本体、PyMuPDF/MuPDF、Ghostscriptのソースツリーは含めません。それぞれのライセンスについては `THIRD_PARTY_LICENSES.md` を参照してください。
