# 内部TestFlight 1.0.3（14）

仕事キー `oshaberi-flutter-testflight-20261217`。2026-12-17の本人依頼により、バナー修正後のFlutter版を既存本人向け内部TestFlightへ提供する。App Store一般公開・Android配布・新規tester/証明書・本人端末操作は行わない。

ASC `6785041220` の表示名は「おしゃべり日記帳」、Bundle IDは `com.daitaina.oshaberi-nikki`。開始時点では公開済み/最新TestFlightは1.0.2（13）、最新uploadも終了済みで進行uploadなし。次を1.0.3（14）に固定した。既存内部group「Team (Expo)」は本人1名、既存13のインストール履歴がある。別アプリのgroupは流用しない。

初期キャッシュの既存Store profileのapplication identifierは `C8A6C4FS4B.com.daitaina.oshaberi-nikki`、Teamは `C8A6C4FS4B`、有効期限2027-06-18。既存のローカルDevelopment identityとXcode Cloud Managed Store署名を利用し、証明書を新規発行しない。内部限定ON、Xcodeの自動採番OFF、symbols ON。正式repoの固定commitからRelease arm64 Archiveを作り、同じArchiveから1回uploadする。

## 提供完了（2026-12-17）

**1.0.3（14）はApple処理・暗号化回答を終え、既存内部グループ「Team (Expo)」で「テスト中」（期限切れまで90日）。既存本人テスター1名が利用できる状態を確認した。** [ビルド詳細](https://appstoreconnect.apple.com/teams/d4692217-58f1-459f-ba8d-d3f376974167/apps/6785041220/testflight/ios/65e52337-240f-4ae3-bf14-13141c50c1a8) / [グループ](https://appstoreconnect.apple.com/teams/d4692217-58f1-459f-ba8d-d3f376974167/apps/6785041220/testflight/groups/9977549a-95c9-432d-ad55-7ea96475a224/builds) / [実画面](qa/banner-testflight-20261217/asc-build14-testing.png) / [提供結果](qa/banner-testflight-20261217/asc-release-result.json)。

固定製品ソースc31a500から作った同じArchiveを、既存Xcodeアカウントの通常GUIでStore署名し、内部限定・symbols ON・自動採番OFFで**uploadを1回**実行した。CLIの通常exportはアカウント/署名の取得に失敗したが、GUIの既存Cloud Managed署名で成功した。新規証明書は作成していない。送信前の現物照合とAppleの受付・既存グループ提供まで完了し、本人端末のインストール操作は行っていない。

送信IPA SHA-256は `c392c777d0e5efa975a6738d542b4182471faae27f2d82cb333bc3dc2b475d2d`。[IPA照合](qa/banner-testflight-20261217/ipa-upload-verified.json)：Release arm64、ID/番号/Team、internalOnly、getTaskAllow=false、既存証明書、6つのbinary UUID、AOTコード、60PNG/JSON、公式テスト広告、fixture非混入を確認。Runner/App/Flutter/objective_cのdSYMと送信symbolsはUUID一致。XcodeがArchive Info.plistに成功receiptを1件追加し、他144fileは当初SHAのまま。[Archive受付](qa/banner-testflight-20261217/archive-after-upload.json)。

[既存Cloud証明書](qa/banner-testflight-20261217/verified-cloud-signing.json)は2026-11-29発行済みのleaf SHA-256 `aff7fc250256acb9391ea5b7fe2072f73472b688dd7d11e833a25d18eec2d943`。GUIが本アプリのprofileを更新して既存leafを含めた（期限2027-11-29）。上の2027-06-18という値は初期キャッシュprofileの履歴で、送信に用いたprofileとは別。

Appleの実質問は「Apple OS以外/併用の標準暗号アルゴリズム」「フランス配信予定：いいえ」で保存。自前のDart 3.14.0 SecureSocket/TLS実装を根拠とし、独自暗号とはしていない。本アプリの現行App Store配信先を読取りで日本1か国と確認し、今回も既存本人向け内部提供のみで地域を拡大していない。[回答](qa/banner-testflight-20261217/encryption-answers.json) / [配信地域](qa/banner-testflight-20261217/own-current-territory.json)。他アプリの地域回答を流用せず、Info.plistの暗号宣言を追加していない。非免除暗号なしとの判定を、stripped binaryの文字列不在だけから導いていない。

日本語の[テスト案内](qa/banner-testflight-20261217/what-to-test-ja.txt)を完全一致で保存。バナー/4タブ、入力→確認→保存/ホーム帰還、音声の途中表示と停止/再開、公開版からの既存日記/設定/解放状態の引継ぎを案内した。実機の音声・公開版上書き更新のデータ保持は、本人のTestFlight操作で確認する未検証範囲。アプリを削除せず更新する。

アップロードは警告付きで成功した。iOS26.5 SDKは受理され、2027年4月以降に必要となるiOS27 SDKの予告が表示された。またGoogleMobileAds/UMP静的SDK由来stubの別dSYM欠如2件が表示された。4つの主要dSYMは保全・送信済み。今回SDKを更新したり、警告回避のために再uploadしたりしていない。

[最終整理](qa/banner-testflight-20261217/release-cleanup.json)：新規Project/Simulatorなし。正式Archive/IPA/dSYM/symbols/受付・画面・ログを保護し、再現可能な所有IPA展開3件と、一致確認済みの今回のXcode一時pipelineを整理。診断用suffix/cacheは先に整理済み。既存SimulatorはShutdownのまま、QA用対話leaseと所有watcherは終了した。既存Xcode/Safariや他taskは止めず、元6タブと提供結果1タブを保持した。

## 配置と検証

Google公式の[非推奨配置](https://support.google.com/admob/answer/6275345?hl=ja)と[推奨配置](https://support.google.com/admob/answer/6275335?hl=ja)に基づき、本文→下部ナビ→非クリック余白/区切り→高さ50の広告枠→OS SafeAreaに変更。25 logical pixelsの区切りは実装上の選択で、Google必須値ではない。幅320未満では広告をrequest/mountせず枠だけ保持し、縮小/切取はしない。入力/確認/詳細に広告を追加しない。

[関連13件のテスト](qa/banner-testflight-20261217/tests.log)と[analyze](qa/banner-testflight-20261217/analyze.log)は合格。load/fail/remount、4タブ、280/320幅・高さ568・文字1.8倍・keyboard/push/popを検証した。入力routeのテストでは小画面のscroll表示を明示している。

[実iOSホーム](qa/banner-testflight-20261217/ios-home.png) / [カレンダー](qa/banner-testflight-20261217/ios-calendar.png) / [設定](qa/banner-testflight-20261217/ios-settings.png)。既存iPhone17/iOS26.5を再利用し、公式sample bannerのTest mode、4タブ、詳細へpush/戻りを確認。日記原文/ID/createdAt・旧raw/旧ファイルSHA・Kaito/未知解放・日次広告日・下書きはrevision30のまま保持。[照合](qa/banner-testflight-20261217/ios-state-check.json)。Simulatorは通常shutdown済み。新規Project/Simulatorは作成していない。

## 配布と未確認（当初の準備記録）

正式成果物/ログは `/Users/nishiyama/Library/Developer/OshaberiNikkiQA/build14-internal-20261217-01a280cf`、Archiveは `/Users/nishiyama/Library/Developer/Xcode/Archives/2026-12-17/OshaberiNikki-1.0.3-Build14-Internal.xcarchive` に保護する。当初は準備段階だった。最新結果は冒頭の「提供完了」を参照。

広告はGoogle公式テストIDのみ。Flutter engine内の標準暗号実装も考慮し、未確認の非免除暗号なし宣言を外してAppleの実質問で確認する。独自の暗号化/暗号保存/独自通信は実装しておらず、SHA-256は保存内容の整合確認に使用する。

実機の日本語音声・権限/中断、公開版からFlutter版への本人端末での更新/データ保持は未確認。既存保存を保護し、アプリを削除せずTestFlightで確認する。所有fixtureの合格を実機保証とは呼ばない。

## 作成済みArchiveと送信前停止（解消済みの履歴）

固定製品ソースは [`c31a50010c20511c6ae85065426706ac0c9d8fae`](https://github.com/taikipapa/oshaberi-nikki/commit/c31a50010c20511c6ae85065426706ac0c9d8fae)。同ソースからXcode26.6でRelease/iphoneos/arm64 Archiveを1回作成し、既存Development identity＋有効な既存wildcard profileで署名を確認した。Store署名済みIPAとは区別する。[現物照合](qa/banner-testflight-20261217/archive-verified.json)：ID/番号/Team、音声・旧保存bridge、キャラ60PNGとJSON一致、公式テスト広告、fixture/debug snapshot非混入、既存1024px不透明アイコンを確認。

Runner/App/Flutter/objective_cのdSYM UUIDは現物と一致。GoogleMobileAds/UMPの元SDKはar形式の静的ライブラリ、Archive中の約51KBの枠はXcode生成stubで別dSYMなし。最初の全framework一律検査をそこで停止し、元SDK形式と[Google SDKチームの説明](https://groups.google.com/g/google-admob-ads-sdk/c/EUpnsUuV2bU)を確認後、この2つだけを区別して再照合した。製品ソース/Archiveの再作成はしていない。

**この初回停止時点ではStore export/uploadは各0回だった。後述の通常GUI経路で送信・提供を完了した。** [停止記録](qa/banner-testflight-20261217/export-stopped.json)：Xcodeが標準一時フォルダにランダム名のdistribution出力を作るため親Tを宣言したところ、共通guardが別アプリCode Helper PID980の使用中socketを検出してexit74。実際のexportコマンド起動前に停止した。専用TMPDIRを指定したFoundationの小さな確認でも、標準temporaryDirectoryは共通Tを返し、出力先の分離が確認できなかった。他アプリの停止・guard変更・lease迂回はしていない。

当初の再開条件はXcodeの標準distribution一時出力の扱いだった。本人指定の局所例外と既存GUI経路で解消した。既存Archive・固定ソース・既存署名照合・Export/UploadOptions・検証scriptは正式保存先に保持しており、確認後は今回の許可範囲で同じArchiveからStore export/IPA照合→1回upload→Apple処理/暗号質問→既存内部groupのinstall可能確認を続ける。Appleの暗号に関する実質問と提供地域の確認も残る。他アプリの地域回答を流用しない。

[整理記録](qa/banner-testflight-20261217/cleanup.json)：新規Project/Simulatorなし、既存SimulatorはShutdown、今回追加Safariタブは閉じ既存6タブ保持。所有build/git/Reporter残留なし。専用の短いSwift診断cacheだけ整理し、正式Archive/dSYMと次工程用build cache・検証記録は保護した。

## 復旧調査と本人指定の通常経路（12月17日）

追加probeでは専用TMPDIRの受信とFoundation/dirhelperの結果を分けて記録。unsigned nativeはsuffixをhonorしたがsigned getconfは無視。追加sandboxの所有fixture46件＋実行用14件は合格したものの、実signed Xcode export（PID92300）は標準Tへのlogbundle作成を拒否されexit70。制約下のNoAccounts/NoSigningを実account不足と断定していない。このrestricted local exportは1回、upload0。元Archiveの145file SHAとc31製品treeは保持。

その後、本人が固定メインで「こっちの安全の判断？ そんなんは無視して行って。」と指示したことを公式読取りで確認。今回追加した共有T全体の排他予約・専用suffix/追加sandboxは【この同じArchiveの内部TestFlight】に限り外す。標準Xcodeの `Runner_<timestamp>.xcdistributionlogs` / `XcodeDistPipeline.*` 等の一意tempとApple管理cache/account/既存署名サービスを通常のAPIで使用する局所例外。globalguard/policy/SIP変更、他者停止、秘密DB編集、実行前hook迂回、新cert/一般公開の許可ではない。正式QA・Archive read・必要なXcode資源には既存guardを継続する。

共通機構の改善提案は中止。署名済Xcodeをguard作成子へ向ける公開設定がなく、モデル単体では解決しないことを記録した。新しい通常export先 `preflight-export-normal` を1つ使用し、同じArchiveから通常経路で再開する。詳細は正式QAのhuman-normal-export-exception.json/normal-export-action.jsonに保持する。
