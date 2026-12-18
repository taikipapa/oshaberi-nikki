# おしゃべり日記 開発規約

## カレンダーの祝日名（2026-12-19）
日付の直下に赤字で祝日名を表示する。通常の日曜には名称を付けない。日付と点数の間に収め、長い名称は折返し・短縮し、長押しと読み上げでは正式名を提供する。内閣府の[公表データ](https://www8.cao.go.jp/chosei/shukujitsu/gaiyou.html)の1955〜2027年を対象とし、振替休日と国民の休日を区別する。公表範囲の更新時は tool/update_japan_holidays.py で再生成する。

Flutter SDKの他案件との競合が発生したため、下記の第2環境の増設条件は充足済み。第1・第2とも Flutter 3.50.1（ae9b586f34a8443573f82ef57c3bf914a908cbf7）、Dart 3.14.0。第1は /Users/nishiyama/Development/flutter と /Users/nishiyama/.pub-cache。第2は /Users/nishiyama/Development/flutter-env-2 配下の flutter、pub-cache（PUB_CACHE）、home（HOMEとその配下のDart設定）、tmp（TMPDIR）、outputs（案件・作業別の出力）を使い、guardにこの親パスと flutter-sdk-2 を宣言する。共用checkout等は引き続き個別に排他する。空いている既存環境を優先する。


## プレミアムプランの購入画面（2026-12-19 本人是正）
金色のマークとタイトルを一組で中央に置き、戻る矢印と高さをそろえる。現在のプラン表示と購入準備中の注記を外す。月額300円・初回1か月無料・アイコン付き3特典・「購入する」・枠なし「購入を復元」・横並びの利用規約とプライバシーポリシーを固定下部メニューの上に1画面で表示する。小画面や文字拡大時は料金を横並びにし、特典を短く表示する。

購入ボタンは表示のみで押下処理を持たず、購入の復元は既存の準備中ダイアログを維持する。販売開始・権利変更・配布は行わない。規約本文とポリシー移動確認を維持する。

[添付相当のFlutter見本](docs/qa/plan-20261219/plan.png) ／ [小画面・文字1.6倍](docs/qa/plan-20261219/plan-small.png) ／ [テスト](docs/qa/plan-20261219/tests.log) ／ [解析](docs/qa/plan-20261219/analyze.log)

## 利用規約と広告設定（2026-12-19 本人指示）
設定とプレミアムプランの利用規約は同じアプリ内画面を開く。本文の正本は flutter_app/lib/ui/terms.dart。拡大時も全文をページ送りで表示する。購入・復元は未提供。アプリ情報とOSSライセンスは維持し、不適切な広告の独立行を外す。問い合わせの副題と共通確認画面で、既存の窓口に表示日時と内容を知らせる手順を案内する。日記は添付しない。

広告のプライバシー設定は共通確認後だけ端末設定を開く。iOSはアプリ設定、Androidは公開されたシステムの広告設定、プライバシー設定、一般設定の順。広告設定は端末によって存在しない。既存のATT復帰時再判定は維持し、本人指定によりUMPは導入しない。OS設定は広告配信事業者の同意管理を代替するものではない。

[全文・画面見本・検証範囲](docs/qa/terms-settings-20261219/README.md)

## 外部サイトの確認（2026-12-19 本人指示）
設定の問い合わせ・ホームページ・プライバシーポリシーとプレミアムプランの同ポリシーは共通の confirmSite を使う。「サイトに移動します。よろしいですか？」と等幅・枠なしの「キャンセル」「移動」を表示し、移動だけが外部ブラウザの起動を依頼する。キャンセル・外側タップ・戻るでは起動しない。問い合わせは[本アプリ専用サポート](https://taikipapa.github.io/oshaberi-nikki/support.html)を開く（HTTP 200、問い合わせ先掲載確認済み）。アプリの直接メール起動を廃止し、日記・設定・端末情報をURLに付けない。利用規約はアプリ内で開く。

本人承認で公開された[公式ホームページ](https://daitaina-games-website.daitaina-games-website.workers.dev/apps/oshaberi-nikki/)と[プライバシーポリシー](https://daitaina-games-website.daitaina-games-website.workers.dev/apps/oshaberi-nikki/privacy/)に切り替えた。両方ともHTTP 200、タイトルは「おしゃべり日記帳 | DAITAINA STUDIO」「おしゃべり日記 プライバシーポリシー | DAITAINA STUDIO」。DartのDiarySiteとiOS・AndroidのopenWebおよびtool/configure_native.pyの許可先を一致させ、完全一致で上記3ページだけ許可する。ストア登録は変更していない。

[Flutter検証](docs/qa/contact-web-20261219/tests.log) ／ [静的解析](docs/qa/contact-web-20261219/analyze.log)。起動はMethodChannelの代替処理で確認した。AppDelegate構文、実ハンドラのiOS Simulator SDK・FlutterでのSwift型検査、Android SDK 36・Flutter埋込みライブラリでのKotlinコンパイル、生成元との一致を確認した。実機・全体ビルド・配布は未実施。

## よくある質問（2026-12-19 本人指示）
設定の「よくある質問」は「使い方」と同じページ表示を使う。保存先、アプリ削除、1日1件、過去の日付、カレンダーからの編集、音声入力の許可、広告報酬の7日間を案内する。音声入力はiOSでマイクと音声認識、Androidでマイクの設定を案内する。バックアップや復元を保証しない。

[Flutter描画見本](docs/qa/faq-20261219/faq.png) ／ [設定への復帰・文字拡大・保存等のテスト](docs/qa/faq-20261219/tests.log) ／ [解析](docs/qa/faq-20261219/analyze.log)

## 設定の使い方（2026-12-19 本人指示）
「設定」の「使い方」はアイコン、見出し、一言の案内で日記の点数・本文入力・点数だけの保存・カレンダー・編集と削除・キャラクター・配色を案内する。準備中の機能は載せない。下部メニューと広告枠を固定し、小画面や拡大時は既存のページ送りで全文を表示する。戻ると元の設定一覧に戻る。

[Flutter描画見本](docs/qa/guide-20261219/guide.png) ／ [設定からの往復と文字拡大等のテスト](docs/qa/guide-20261219/tests.log) ／ [静的解析](docs/qa/guide-20261219/analyze.log)

## カレンダーの境界と祝日（2026-12-19 本人追加指示）
日付行はセル上端から3論理ピクセル下に置く。記入済み背景・今日枠・タップ範囲は同じセルを使い、翌週の日付の少し上で切り替える。点数は日付から半週分下に従来色で表示する。土曜は青、日曜と日本の祝日・振替休日・国民の休日は赤。重複時は赤を優先し、未来日も色分けしてタップ禁止を維持する。

出典は[内閣府「国民の祝日について」](https://www8.cao.go.jp/chosei/shukujitsu/gaiyou.html)。公式CSVの1955〜2027年の1,067日を抽出して全件照合した。アプリはオフラインで判定し、範囲外は曜日のみ色分けする。公式更新時はリポジトリ直下で `python3 tool/update_japan_holidays.py` を実行し、出力年・件数・差分と生成ファイルのCSVハッシュを確認する。新しい年の例をテストに追加してFlutterのカレンダーテストを再実行し、年範囲を更新する。

Flutter合成見本 [12月の境界](docs/qa/calendar-holidays-20261219/december.png) ／ [9月の祝日・休日](docs/qa/calendar-holidays-20261219/september.png) ／ [検証](docs/qa/calendar-holidays-20261219/tests.log) ／ [解析](docs/qa/calendar-holidays-20261219/analyze.log)

## キャラクター一覧の選択表示（2026-12-19 本人指示）
「選択中」は押下反応・再保存なし。通常選択、広告解放、保存の途中で「確認しています…」や全ボタンの無効色を出さず、保存確定後に選択表示を変える。連打は処理内で防ぎ、選択時・保存時の権利判定を維持する。報酬保存が失敗した場合だけ再試行を表示し、同じ報酬を再利用する。

[途中フレームと権利のFlutterテスト](docs/qa/character-selection-20261219/tests.log) ／ [解析](docs/qa/character-selection-20261219/analyze.log)。広告はテスト用の代替処理を使用。

## カレンダーの月送り（2026-12-19 本人指示）
タイトル・年月・曜日・日付・点数・余白で左へスワイプすると翌月、右なら前月。指を離したときに矢印と同じ処理で1か月だけ移動し、週ページを先頭に戻す。誤操作を避けるため、横移動が48論理ピクセル以上かつ縦移動の1.3倍を超える場合に限る。キャンセル・下部メニュー・広告枠は対象外。日付タップと矢印は維持する。

[年越し・操作範囲・キャンセル等のFlutterテスト](docs/qa/calendar-swipe-20261219/tests.log) ／ [静的解析](docs/qa/calendar-swipe-20261219/analyze.log)

## カレンダーの点数位置（2026-12-19 本人採用）
日付の位置は上記の追加指示を優先し、点数の中心を同じ曜日の翌週の日付との中間に置く。最終週も半行分下に配置し、点数は15の太字で幅に合わせる。記入済み背景・今日枠・タップ領域はセル全体。本文の有無は表示しない。未来日は無効、記入済みは閲覧、未記入は選択日の入力へ進む。固定メニュー・広告枠・週のページ送りを維持する。

[12月のFlutter描画見本](docs/qa/calendar-20261219/december.png) は合成データを使い、19日を今日としている。実機・実広告・配布は対象外。

## 設定とカラーテーマ（2026-12-19 本人採用）
設定では点数入力と日記入力方法の説明行を除き、一覧だけ縦スクロールを許可する。下部メニューと広告の位置は固定する。カラーテーマは背景操作を遮断し広告枠より上に置く下部パネルとする。中央タイトルと下線、4色見本と名称の横スクロール、選択枠とチェック、等幅の枠なしキャンセルと決定を使う。「選択中」の行や利用案内は置かない。

クラシックと無料4色、権利がある場合の追加25色を選択時に反映し、決定で保存、取消で復元する。未加入の25色は暗幕と金色のPremiumMarkを表示し、タップ、波紋、プレビュー、案内や遷移を無効にする。以前のページ送り・有料色プレビューの記述はこの範囲で更新する。未知の保存値は変更なしの決定や取消で書き換えない。


## Flutter SDKの競合時の増設（2026-12-18 本人指定）
- 固定メインの本人指示 `01a28996-9b3f-7eb1-a9b7-897d5e85584a` により、今は増設せず、次に他案件とFlutter SDKの利用が実際に競合した時点で、同じ版の第2環境を用意する。以後は空いている既存環境を優先し、両方が使用中で第3環境が必要になった場合に限り、同じ手順で追加する。追加環境は継続利用のため保持する。
- 環境ごとに書き込むキャッシュ・出力先・guardの宣言を分ける。実際に共有する資源は既存の排他を維持し、共通guardは変更しない。[運用手順](docs/WORKFLOW.md)に従う。

## 本人指定：作業チャットのモデル・推論（2026-12-18）
- 固定メインの本人指定（「アストラの6.3」「低」、turn `01a28954-d45c-76a2-9b17-467fc557ee2c`／`01a28955-091c-7e20-8e0d-55500dc272e3`）を公式read_threadで確認。おしゃべり日記の作業チャット①②③は **GPT-6.3 Astra／推論 低** を使用する。
- メインから既存①②③へ公式 `send_message_to_thread` で依頼するたび、`model="gpt-6.3-astra"` と `thinking="low"` を毎回明示する。前回設定の継承や本文に書くだけで済ませない。
- 対象はこのProjectの既存作業①②③だけ。メインチャット・他Projectのモデル／推論は変更しない。新しい作業チャットやsubagentを増やす依頼ではない。

## 本人是正：通常Xcode経路で再開（2026-12-18）
- 本人原文「んー、やり方が違います。ルールを確認し、もう一度やり直してください。」（固定メインturn `01a285e9-f9aa-7343-9d80-0b68d1bf1c0a`）を公式確認。Safari認証を全pipelineの必須条件とした早い停止と案内を撤回し、既存Xcode Accounts／Organizer／Cloud Managedの前回成功経路から再開する。Safariだけを唯一の照合手段とせず、本アプリの正式送信・提供記録や既存正規sessionも根拠とする。認証回避・credential DB変更・新証明書発行はしない。
- 現在確認できる本アプリの正式Archive／Apple receipt／内部提供記録は1.0.3 (14)。現時点のremote最新と偽らず、この本アプリ自身の利用可能な最新送信記録と現source14を根拠に次を1.0.3 (15)とする。Xcode標準配布・Apple validationでの照合を維持する。browser認証必須gateやlive ASCという特定手段だけを要求するhelper条件は置かない。
- 別taskのArchive／apple-signing／xcode-distribution leaseと重なる作業は同一guard invocationで正規解放を待つ。独立した製品採番・文書・読み取りは別の実資源宣言で継続できる。他taskの進行配布／未保存画面を横取りしない。今回の配布承認と内部限定・保存保護は継承する。

## 本人の当回明示依頼：新しい内部TestFlight（2026-12-18）
- 仕事キー `oshaberi-testflight-20261218`。固定メインの本人原文「テストフライト作成してください。」を公式read_thread、turn `01a285e2-8a2a-71d3-b7c7-6c3574fd3d58` で確認した。今回に限り、最終 `d91c9f12026732a538c77a75cd0ab16a0dd4ae28` の100PNG／2020speech／新機能を含むFlutter版の必要採番・通常commit/push、同一treeのRelease arm64 Archive／署名export／1回upload、Apple処理・既存本人向け内部groupへの提供確認まで実行する。過去Build14の許可を流用しない。
- ASC `6785041220`／iOS `com.daitaina.oshaberi-nikki`／既存Team・group・現version/buildを実照合して重複しない番号を固定する。既存Flutter/Xcodeのローカル経路を維持し、EAS導入／新cert／別Team／新アプリ／外部tester追加／Android配布／一般公開／本人実機操作は行わない。
- 通常Releaseは既存本番AdMob ID、プレミアムテストSwitchは非表示のまま。実広告クリック／報酬視聴／実購入なし。100PNG／2020catalog、usage strings、fixture／個人日記非混入、dSYM UUID、保存／永久権利保護を確認する。通常Apple署名/account/cache／一意distribution tempは前回の標準ローカル経路で利用し、共有cache/logを独占する追加制限やglobalguard／hook／policy変更は設けない。その他の共有資源と出力は既存guardへ宣言し直列化する。
- 既存Simulatorアプリ／保存データ、正式Build14 Archive／IPA／dSYM、保護v1六差分、制作原本／stagingを保持。成功／停止／真に必要な本人操作は固定メインへ公式1回通知してreceipt確認し、uploadだけを提供完了としない。現行記録は [今回のTestFlight](docs/TESTFLIGHT_20261218.md)。

## 12月18日 素材統合の正式入力
- 本人承認の②45枚・③50枚が完成し、①が生成原本byte／SHA／RGBA／1086×1448／透明alphaを照合して他19体95枚を正式取込み。ミリア既存5枚と合わせ20体×5表情、100PNGを正とする。`tool/flutter_portraits.json` とFlutter内の採用PNGを再生成入力として管理し、exportで旧Expo3枚を復活させない。共通resolverは全20体にhappy→joy／worry→concern互換を持つ。点数bandや保存済みIDは変更しない。
- 制作prompt／参照／採否・原本hashは `docs/qa/character-remake-20261218/` に保全。Flutter旧3枚×20だけを撤去し、Expo原画／prototype／生成原本／staging／保護v1六差分は保持する。100枚の実描画と最終bundleを確認する。厳密なpixel registrationやアニメーション完成とは扱わない。下の未完成95／旧57保持は引渡し前の段階の履歴。

## 本人追加承認：セリフの増量（2026-12-18）
- `oshaberi-dialogue-variation-20261218`。整えた元740候補を各配列の先頭に保持し、active20体×101＝2020候補へ拡張する。各人の既存13カテゴリを、12種類は各8・本文方式選択は各5とする。本人指定カイトchoice／ミリア指定文も候補として保持する。
- 以下の「全740」「旧候補数維持」は増量前の段階の記録。新たな承認により総数制約を2020へ更新し、候補を減らさない。最大2行／各行18書記素／意味で改行／読点句点なし／口調と対象場面の区別、descriptionの別規則、原本保護は継承する。語尾だけの水増しや無限生成にしない。
- 正式curated sourceから決定的に再生成し、重複・カテゴリcoverage・元740保持・全2020の実2行描画を検証する。保存済みcommentやタイマー再抽選の追加は行わず、session固定の既存選択を使う。

## 本人追加承認：12月18日の画面・試験権利・新素材
- 現行の統合仕様は [LOCAL_PREVIEW_20261218](docs/LOCAL_PREVIEW_20261218.md)。保存済み閲覧は保存直後と共通の固定scene／結果rendererを使い、Home入口は管理callback無し、Calendar入口だけ鉛筆／ゴミ箱と既存削除確認を表示する。読むだけでsave／3秒帰還／保存後広告を発火しない。旧詳細route・Calendar月一覧は撤去し、日付の固定2行領域・n点・未記入の選択日／未来日条件を保つ。
- active20体の全740speechは意味で最大2行、各行18書記素以下、読点／句点なし。？／！は許容。名前は独立header、130枠／全文／口調／候補数を維持し、通常・小型の実描画も検証する。descriptionは別に1行12書記素以内、句読点／？／！なし。Flutter用curated再生成元を正とし、Expo TS／legacy hana／保存済みcomment／本人本文は短文化で書き換えない。
- キャラ選択一覧だけscrollを許容する。Home等の固定画面と入力modal本文欄の例外を混同しない。ミリアは共通resolverで全画面に採用5枚を使い、旧happy／worry互換を保持。Flutter旧3枚を除去し、旧Expo原画／prototype／正式証跡／v1六差分を保護する。
- 本人は残り19体×5枚の新画像作成と差替も承認。既存②③は各専用 `.qa/character-remake-20261218/producer02/`／`producer03/` の非製品stagingだけを書ける。①が唯一の製品統合writerとして、完成manifest／alpha／identity／実視／正式保全後に取り込む。未完の95枚を採用済みとせず、揃う前に旧57を削除しない。画像待ちだけで独立機能の試用・SDK解放を止めない。
- プラン案内は初回1か月無料／以後月300円。購入・復元は準備中、他appの特典／URL／SKU／権利を持ち込まない。設定はicon＋項目名を参照して用意し、未確定リンクは準備中。問い合わせは上記の外部サイト確認の規定に従う。
- 開発／明示内部構成だけ「プレミアムテスト」ON/OFFを原子的に保存する。ONは広告全種なし・全20キャラ・既存premium25配色を試用可。実購入や旧永久権利への加算を偽装せず、OFFは正規権利と元のfree／未知themeを再評価・復帰。load／attach／show直前にも権利とepochを照合する。通常Store Releaseで自由解放のSwitchを公開しない。
- 次版からの新しいearned報酬だけ7×24時間のUTC grantを別version mapへ保存。旧unlockedとbase4は永久保持。earnedAt／grantId／固定expiryで重複・保存再試行・rename後応答失敗でも延長し直さない。失効した選択だけ明示fallbackへ、進行Editor／本文／voice／draft／過去characterIdは保持する。起動／復帰／選択／commitと次期限への前景単発Timerで判定し、OS常駐や時計変更なし。解放popupは中央タイトル＋下線、本人指定本文＋7日説明、同幅のCancel／広告を見る。
- TestFlight／採番／Archive／署名／配布は当回未依頼のまま。実マイク録音はagentが開始しない。全finalの末尾件数表／監視停止／完了時1回公式通知とreceipt確認を維持する。

## 本人採用：入力ポップアップ・自由試用・ホーム簡素化（2026-12-18）
- 仕事キー `oshaberi-input-modal-preview-20261217`。現行仕様と試用手順は [INPUT_MODAL](docs/INPUT_MODAL.md)。手入力／音声入力は背景操作を遮断した専用popup。通常画面の固定配置は維持し、本文欄内のscrollだけを例外とする。OKは既存の一度だけ保存へ、やり直すは今回開始時本文へ戻す。未確定入力はpendingInputとして原本文と分け、背景化／閉じる／権限拒否で元の日記・draftを消さない。
- popup／OS keyboard中はAdWidgetを外し、BannerAdを保持する。遷移終了とkeyboard消失後に戻す。既存footerの25／50、広告頻度、3秒idle、単一voice owner、候補IDと競合保護を維持する。
- 本人の自由開閉依頼により既存iPhone 17のSimulatorへ開発アプリを更新導入し、サーバーなしでアイコン再起動できる状態を残す。通常Apple管理のXcode cacheとCoreSimulatorログは当回だけ標準API利用を許容し、排他予約や直接削除はしない。global guard／policy／hook変更、他task停止、TestFlight／採番／配布署名／本人実機操作の許可には広げない。その他の書込みは既存guardを継続する。
- 本人追加指示でホームの「書きかけN件」「続きを書く」と専用draft選択経路を削除する。既存ActionSlotの大きな日記アクションを使い、draft件数でキャラ／コメント矩形を動かさない。保存原本・中断保存・通常編集開始時の日付別復元は保持し、新しい代替draft入口を作らない。
- 実マイク録音はagentが開始しない。音声mock画像を実録音と呼ばず、実認識／Android実行の未検証を明記する。既存試用device／アプリ／データは本人継続利用のため保持する。

## 本人最新指示：監視停止と全finalの末尾状態表（2026-12-17）
- 「定期監視・自発的な途中経過投稿をしない」と「実際に固定メインが返信する際の末尾状態表は必須」は別の規則であり、前者は後者を一切免除しない。本人の最新是正 `oshaberi-main-status-rule-20261217` は古い監視/報告/表の条項より優先する。
- 固定メインの全final（受付/相談/仕様確定/質問/是正/完了の短い返信も含む）の最後に、必ず **稼働中 Nチャット・ToDo M件** と単一の `| 状態 | 内容 |` 表を置く。ToDo 0件でも件数を省略しない。🟢実作業、⬜承認済み実行待ち、🟡確認待ち（ToDo数外）、🔵今後の課題を区別し、完了行は除く。次相談予定の手入力/登録済み日記閲覧等の今後の課題も消さない。
- 定期read_thread/ps/registry監視、常駐/自発的な中間投稿は再開しない。末尾表のために監視しない。本人の依頼へ答える都度確認と、担当完了通知時の公式read_thread回収は監視停止と矛盾しない。未確認状態を作業中/PASSにしない。
- 固定メインはfinal送信前に「件数・単一表・残件/今後の課題・本文との整合」を自分で確認する。これは返信作成上の確認であり、新規テスト/監査チャット/承認ゲート/daemonを作らない。
- 承認済み作業、guardの同一invocation待機・安全な自動再開・所有資源の必要管理は継続する。担当は完了時に1回、結果/SHA/検証と未検証/固定見本/残件/整理を固定メインへ公式通知してreceipt確認。完遂できない停止/本人判断が必要な場合は、その結果と具体的な必要事項を1回通知する。単なる経過報告はしない。
- データ保護/TestFlight当回明示指示/唯一writer①/メインと作業①②③/共通guardとcleanupを維持する。

## 本人追加仕様：本文方式選択と保存済み結果（2026-12-17）
- 仕事キー `oshaberi-diary-choice-result-20261217`。点数確定後は全20体の口調に合わせた本文方式の質問と、同幅の音声入力/手入力（アイコン＋文字）、全幅の日記は書かない。過去の入力設定で強制せずrawは保持する。
- 戻るはSafeArea内左上48以上で統一し、scoreを中央へ。結果の戻る/confirm保存ボタンは廃止。skip/入力終了が同じ自動保存入口を使い、成功後だけ結果・得点bandに応じた固定表情/コメントを表示する。新規skipは本文空、既存/再開/現在の非空本文は保持し、skipを本文削除に使わない。
- 結果可視frameから3秒無操作で帰還処理、専用ホームへボタンも同じ入口を使用。ページ送りのアクセシビリティ操作でもreset、背景/別Tab/dispose/帰還開始でcancel。保存中/失敗には帰還しない。候補ID/日時/全文/コメントと保存競合保護を維持する。
- 広告は保存後のホーム帰還切替点だけ。従来の当日最大1回・実表示時mark・未準備/失敗skip、IDと既存timeout、単一footerの25/50を維持する。前景/帰還所有権をload後のshow直前にも照合し、ホームを先に見せて広告を後追い表示しない。1日1回はアプリの既存頻度でGoogle共通数値規則ではない。
- 本文manual popup/keyboard/欄内scroll/広告hide詳細は未回答。このbuttons指示から詳細の採用を推定せず、暫定経路と残件を分ける。配布/採番/Archive/署名/本人端末操作は当回未依頼につき実施しない。

## TestFlightは本人の当回の明示指示がある場合だけ（恒久ルール・2026-12-17）

本人の固定メイン原文「テストフライトを作成してほしい場合、私から指示がありますので、勝手に判断でテストフライトを作ろうとするのは今後やめてください。ルールにもしっかりと記載するようお願いします。」を公式read_thread（turn `01a282a2-1036-7870-a1f8-8787451eec64`）で確認。

- TestFlightの作成・更新に向けた採番、配布用Archive/署名、upload、グループ提供/再配布は、その回について本人から明示的な作成・配布指示があった場合だけ行う。
- コード変更・バグ修正・広告本番ID利用・検証の許可から、配布の許可を推定しない。過去に一度得た配布許可を次buildへ持ち越さない。下のBuild14配布許可/完了はその回だけの履歴である。
- 明示指示がない場合は実装・通常検証・コード保存までで止め、こちらから不要な配布/ASC認証依頼や承認工程を発生させない。本人へ毎回配布確認を求める運用も作らず、本人から指示が出た回だけその範囲で実行する。
- 相談や状態の読み取りは配布の実行とは区別する。配布に伴う認証を、コード変更のために必要と案内しない。


## 共通整理と保存保護
[共通整理規約](docs/CODEX_CLEANUP_POLICY.md)（2026-12-08.1、SHA-256 `e96ed77f912166727dcd1ac40a4ce31e7346da4bba4de87ce738dc0a0297bfe9`）を適用する。Mac正本は `/Users/nishiyama/.codex/policies/development-cleanup.md`。既存正式環境を優先し、他task、未保存、ユーザーの日記・設定・素材・署名、正式成果物を保護する。自分の不要な生成物/processだけ安全整理し、一時環境の有無・整理・保留理由を報告する。旧自動往復監査・固定回数監査・新しい承認ゲートを設けない。

## 2026-12-17 本人承認・Flutter移植
- 正式repo: `taikipapa/oshaberi-nikki`、正式ローカル `/Users/nishiyama/Projects/oshaberi-nikki`。Expo版mainを保持し、`feature/flutter-migration-20261217` の `flutter_app/` で共存開発する。
- iOS/Android一般公開済みという本人申告を継承。現在GitHubと配布binaryの一致は未検証。iOS `com.daitaina.oshaberi-nikki` / Android `com.daitaina.oshaberinikki` を維持し、署名継続を別途検証する。
- 今回は実装・検証・開発記録・feature branchの通常commit/pushまで。Store更新、TestFlight/Play upload、配信、採番、本人端末への導入/初期化、新規証明書・実購入は禁止。
- 旧AsyncStorageを同名shared_preferencesと同一扱いしない。原本を読み取り専用で取り込み、件数・内容・日時照合、冪等性、中断再開、失敗時の保全を検証する。所有fixtureの合格を公開版上書き更新の実機保証と呼ばない。
- 音声は日本語の途中結果を表示し、確定本文と分離する。停止・追加入力・手入力切替・離脱・権限拒否・中断で消失/二重追記を防ぐ。連続認識時間は保証しない。
- 既存20キャラ・セリフ・素材を維持。テーマは共通管理し、新素材生成や未確定の課金・価格・特典・販売を実装しない。広告検証は公式テスト構成のみ。

## 2026-12-17 本人の追加許可：バナー配置と内部TestFlight
- 仕事キー `oshaberi-flutter-testflight-20261217`。本人の固定メイン最新発言を公式read_threadで確認済み。バナー最下部の独立領域への必要最小修正・関連回帰/画面確認に続けて、同じ公開済みiOSアプリの内部TestFlight作成・必要な採番・ローカルFlutter/Xcode Archive/署名/送信・既存本人向け内部groupへの提供確認まで許可。上の配布/採番禁止は今回のこの範囲だけ例外とする。
- iOS Bundle ID `com.daitaina.oshaberi-nikki` / ASC `6785041220` を実照合。version/build/Team/署名/profile/groupは本アプリ自身で確認し、他Projectから値を流用しない。既存keychain/Cloud Managed署名を使用し、新規証明書・別Team/別アプリ作成、Android配布、一般公開、外部テスター追加、本人端末操作は範囲外。
- TestFlightもGoogle公式テスト広告の操作確認用。本番広告・実クリック/実購入はしない。バナーはshell内だけに置き、入力/確認/詳細へglobal overlayを足さない。操作部との非クリック区切り、未load/failでも領域保持、最下部SafeArea、狭幅時の非縮小/非切取を検証する。Googleにない固定dpを必須規約とは呼ばない。
- 採番/必要設定を通常commit/push/読戻しして固定した同一ソースからArchiveし、現物のID/version/build/Team/Release arm64/素材/usage strings/テスト広告/fixture非混入/dSYM UUIDを照合。同じArchiveから正規ローカル経路で1回uploadし、Apple処理と既存内部testerのinstall可能まで確認。正式Archive/IPA/dSYM/受付・提供証跡は保護する。
- 認証/新契約など本人操作が必要なら該当箇所を具体的に報告し、独立して進められる作業は続ける。新しい監査・承認ゲートを設けず、完了/停止/必要操作は固定メインへ1回通知しreceiptを確認する。

## 固定メインと作業チャット
- サイドバー「おしゃべり日記」、固定メイン「おしゃべり｜メイン」 `local/01a280ce-3f03-7a03-8dee-dd7e2f9836df` は相談・仕様確定・割振り・公式read_threadによる状態照会・結果集約を担当する。
- ① `local/01a280cf-b0b2-7033-88bf-8d602bf8608d` は唯一の製品書込み/正式統合担当。
- ② `local/01a280cf-e9ba-79d2-857f-13969ab3961c` は旧保存/移行の読み取り調査、③ `local/01a280d0-09c1-7cd2-ad80-f89ef2755a4c` は音声/画面の読み取り調査。担当変更は本人/固定メインの明示範囲を確認する。
- 独立調査は並行、checkout/SDK/Simulator/出力の共有書込みは既存guardに全資源を宣言して直列化。受信と着手を混同せず冒頭に担当と実作業を短く表示。結果は担当チャットに残しメインが公式読取りで回収し、本人に転載させない。無許可の自動投稿・監査チャット新設なし。
- 固定メインの全final（短い受付/相談/質問/是正も含む）の最後は、ToDo 0件でも必ず **稼働中 Nチャット・ToDo M件** と単一表 `| 状態 | 内容 |`。最新ターンと動作を確認した実担当だけ🟢 作業中、承認済み実行待ちだけ⬜ ToDo、実機/反映等の検証待ちは🟡 確認としてToDo数から除外。将来案はdocs/FLUTTER_MIGRATION.mdの専用節へ記録し🔵 今後の課題の別行。完了項目を表から外す。依存/資源待ちを明記し、解消後の承認済み作業は追加承認なく継続する。
- 実ミスは事実を認めて謝罪し、停止/修正と残件を分ける。未確認をPASS/配布完了/移行保証と報告しない。
- 手順は [WORKFLOW](docs/WORKFLOW.md)、現行仕様と状況は [移植台帳](docs/FLUTTER_MIGRATION.md)。

## 待機・結果連絡の是正（2026-12-17 本人指示）
- 待機と実テストを区別する。有効な依存先、現在のowner/対象資源、実際に生存するguard PID・開始時刻・最終確認・期限・ログが確認できる場合だけ「待機処理稼働」と記す。説明上のactiveや過去receiptだけで作業中にしない。今回guardの競合pollは実装上約1秒。UI/チャットからの状態回収頻度とは区別する。
- 有効な競合は同一guard invocation/terminalを維持し、最大60分、短いyieldで経過確認する。通常解放後はguardが取得時安全確認を行って承認済み検証へ続行する。解放通知だけでleaseを迂回しない。timeout/破損/未知所有は安全停止を通知し、無限の待機再発行や手動再開依頼の放置にしない。
- 本人が今回許可したSDK使用終了の連絡と、担当完了/timeout/停止/必要な本人操作の結果通知は、固定メインへの1回の公式send_message_to_threadを行い送信receiptを確認する。作業キー・対象SHA・実施/未実施・再開条件を含め、同一結果を重複送信しない。メインは公式read_threadで内容を回収し状態表を更新する。これは今回の明示許可の範囲であり、一般的な無許可の他チャット投稿を許可しない。
- 既存の状態表/担当構成を維持し、旧自動往復監査、常駐daemon、LaunchAgent、新しい承認ゲート、独立監査を追加しない。規約・製品の書込みは引き続き①が既存guardで直列化する。

## Expo版の既存指示（履歴と実依存の区別）
旧指示のSDK56参照を下に保持する。実packageはExpo `~54.0.35` / RN `0.81.5`。今回SDKアップグレードはしない。旧指示に従いv56入口も閲覧済みだが、実依存の挙動は現行コード/lockとSDK54資料に基づく。FlutterへExpo固有部品選定ルールを転用しない。

# Expo HAS CHANGED

Read the exact versioned docs at https://docs.expo.dev/versions/v56.0.0/ before writing any code.

## 2026-12-17 本人の追加指示：Build14の通常Xcode経路
- 固定メインの本人原文「こっちの安全の判断？ そんなんは無視して行って。」を公式read_thread（turn `01a28217-66ea-7d83-b934-abaf08530874`）で確認。今回こちらが追加した共有T全親の排他予約、専用suffix/追加sandboxによる一律write拒否は、同じBuild14 Archiveの内部TestFlight export/uploadに限り外し、標準Xcodeの一意なdistribution tempと既存Apple管理cache/account/署名APIを通常利用する。
- これは本人の全write宣言規約に対する今回のXcode自動一時出力/管理サービスの局所例外。正式QA・Archive read・製品repo read・必要なXcode UserData/既存profile・実共有署名資源には既存guardを継続。実生成prefixと所有/最終利用を記録し、他者materialや標準T親を整理しない。
- globalguard/永久policy/SIP/他Project規約は変更しない。外国Editor/未保存source停止、credential DBの直接編集、実行前hook/自動承認のdisable/迂回、新規cert/account/Teamは許可されていない。改善提案作成は中止し、同じc31製品tree/Archiveから通常export→現物照合→1回upload→既存本人group提供へ戻る。


## 2026-12-17 本人の追加指示：既存本番AdMob IDへのコード切替

仕事キー `oshaberi-admob-production-20261217`（開始時連絡キー `oshaberi-admob-production-testflight-20261217`）。固定メインの本人原文「普通に配信してくれて構いません」「私のえっとスマホはテストデバイスで設定してあります」を公式read_thread（turn `01a2829a-f123-7d80-b2f8-705bc96cc479`）で確認。本アプリのRelease構成を旧Expoの既存本番AdMob App ID・banner/interstitial/reward unitへ切り替える。従前の公式sample限定はこのコード構成の範囲で更新する。本人端末のテストデバイス登録・審査通過は本人申告として記録し、こちらで確認済みとはしない。

本人の訂正「テストフライトへ配布してとは言っていません」（turn `01a282a1-29d5-7c83-8955-9d74a466ecd1`）を公式読取りで確認。本件はコード切替・関連構成検証・既存feature branchの通常commit/push/記録まで。更新版TestFlight配布は未依頼であり、ASC認証依頼・採番変更・新Archive・署名/export/upload・ASC設定変更は行わない。表示したログイン依頼も取り消す。前のBuild14に対する個別配布許可を今回へ拡張しない。

旧app.json/src/constants/adUnits.tsにある本アプリ自身のIDだけを使用。debug/profile/自動テストは公式sample、Simulator/emulatorはSDKの自動テストデバイス設定を維持。新広告枠作成・実広告クリック/実購入・本人端末操作・新cert/account・一般公開/Android配布はしない。配置・保存/移行・音声仕様、Build14正式成果物を保護。既存guard/高負荷前診断/整理を継続し、SDK検証は同一の生きた待機から正規取得して実行。①がコード検証完了時に固定メインへ1回通知しreceiptを確認する。

## 2026-12-17 本人承認：同一ホーム内の日記入力・横スライダー
- 仕事キー `oshaberi-inline-diary-slider-20261217`。固定メインの本人採用 turn `01a28425-ce3e-7323-a8de-6a04fa00c104` に従う。ホームの見出し帯と入力中の日付表示を撤去し、対象日データは保持する。
- Home→点数→本文→確認→保存は同一shell下段の切替。キャラ・コメント枠（基本130）・下部メニュー・独立広告領域を共通に保つ。旧別route入力への広告非表示/スクロール許容はこの採用仕様で更新する。広告はoverlayせず、nav→非操作区切り25→予約banner50→OS SafeAreaを一つだけ保持する。25はデザイン値でGoogle公式の数値要件ではない。
- 全画面でスクロールを使わず、長文・一覧は全文/全項目を保つ明示ページ送りで扱う。文字の切捨て・ellipsis・キャラ/テーマの削除で成立させない。本文manualのOSキーボード方針は本人回答まで未確定として保護し、暫定経路を全画面達成と報告しない。
- 点数は0〜100の整数slider、±1、常時表示の「この点数で次へ」。新規表示50を採用操作前に実点数として保存しない。既入力/復元0、旧scoreInputMethod生値、本文・日時・未知設定・既存日記の競合保護を維持する。点数の音声/数字keyboardは使わない。
- TestFlight等の配布・採番は当回の未依頼につき行わない。既存feature branchの実装/必要検証/通常commit/push/readbackまで。
