# 内部TestFlight 1.0.3（14）

仕事キー `oshaberi-flutter-testflight-20261217`。2026-12-17の本人依頼により、バナー修正後のFlutter版を既存本人向け内部TestFlightへ提供する。App Store一般公開・Android配布・新規tester/証明書・本人端末操作は行わない。

ASC `6785041220` の表示名は「おしゃべり日記帳」、Bundle IDは `com.daitaina.oshaberi-nikki`。公開済み/最新TestFlightは1.0.2（13）、最新uploadも終了済みで進行uploadなし。次を1.0.3（14）に固定した。既存内部group「Team (Expo)」は本人1名、既存13のインストール履歴がある。別アプリのgroupは流用しない。

既存Store profileのapplication identifierは `C8A6C4FS4B.com.daitaina.oshaberi-nikki`、Teamは `C8A6C4FS4B`、有効期限2027-06-18。既存のローカルDevelopment identityとXcode Cloud Managed Store署名を利用し、証明書を新規発行しない。内部限定ON、Xcodeの自動採番OFF、symbols ON。正式repoの固定commitからRelease arm64 Archiveを作り、同じArchiveから1回uploadする。

## 配置と検証

Google公式の[非推奨配置](https://support.google.com/admob/answer/6275345?hl=ja)と[推奨配置](https://support.google.com/admob/answer/6275335?hl=ja)に基づき、本文→下部ナビ→非クリック余白/区切り→高さ50の広告枠→OS SafeAreaに変更。25 logical pixelsの区切りは実装上の選択で、Google必須値ではない。幅320未満では広告をrequest/mountせず枠だけ保持し、縮小/切取はしない。入力/確認/詳細に広告を追加しない。

[関連13件のテスト](qa/banner-testflight-20261217/tests.log)と[analyze](qa/banner-testflight-20261217/analyze.log)は合格。load/fail/remount、4タブ、280/320幅・高さ568・文字1.8倍・keyboard/push/popを検証した。入力routeのテストでは小画面のscroll表示を明示している。

[実iOSホーム](qa/banner-testflight-20261217/ios-home.png) / [カレンダー](qa/banner-testflight-20261217/ios-calendar.png) / [設定](qa/banner-testflight-20261217/ios-settings.png)。既存iPhone17/iOS26.5を再利用し、公式sample bannerのTest mode、4タブ、詳細へpush/戻りを確認。日記原文/ID/createdAt・旧raw/旧ファイルSHA・Kaito/未知解放・日次広告日・下書きはrevision30のまま保持。[照合](qa/banner-testflight-20261217/ios-state-check.json)。Simulatorは通常shutdown済み。新規Project/Simulatorは作成していない。

## 配布と未確認

正式成果物/ログは `/Users/nishiyama/Library/Developer/OshaberiNikkiQA/build14-internal-20261217-01a280cf`、Archiveは `/Users/nishiyama/Library/Developer/Xcode/Archives/2026-12-17/OshaberiNikki-1.0.3-Build14-Internal.xcarchive` に保護する。現時点では準備段階でupload/提供未完了。完了後に現物とApple処理・既存group提供を追記する。

広告はGoogle公式テストIDのみ。Flutter engine内の標準暗号実装も考慮し、未確認の非免除暗号なし宣言を外してAppleの実質問で確認する。独自の暗号化/暗号保存/独自通信は実装しておらず、SHA-256は保存内容の整合確認に使用する。

実機の日本語音声・権限/中断、公開版からFlutter版への本人端末での更新/データ保持は未確認。既存保存を保護し、アプリを削除せずTestFlightで確認する。所有fixtureの合格を実機保証とは呼ばない。

## 作成済みArchiveと送信前停止

固定製品ソースは [`c31a50010c20511c6ae85065426706ac0c9d8fae`](https://github.com/taikipapa/oshaberi-nikki/commit/c31a50010c20511c6ae85065426706ac0c9d8fae)。同ソースからXcode26.6でRelease/iphoneos/arm64 Archiveを1回作成し、既存Development identity＋有効な既存wildcard profileで署名を確認した。Store署名済みIPAとは区別する。[現物照合](qa/banner-testflight-20261217/archive-verified.json)：ID/番号/Team、音声・旧保存bridge、キャラ60PNGとJSON一致、公式テスト広告、fixture/debug snapshot非混入、既存1024px不透明アイコンを確認。

Runner/App/Flutter/objective_cのdSYM UUIDは現物と一致。GoogleMobileAds/UMPの元SDKはar形式の静的ライブラリ、Archive中の約51KBの枠はXcode生成stubで別dSYMなし。最初の全framework一律検査をそこで停止し、元SDK形式と[Google SDKチームの説明](https://groups.google.com/g/google-admob-ads-sdk/c/EUpnsUuV2bU)を確認後、この2つだけを区別して再照合した。製品ソース/Archiveの再作成はしていない。

**内部TestFlightの送信・提供は未完了。Store export/uploadは各0回。** [停止記録](qa/banner-testflight-20261217/export-stopped.json)：Xcodeが標準一時フォルダにランダム名のdistribution出力を作るため親Tを宣言したところ、共通guardが別アプリCode Helper PID980の使用中socketを検出してexit74。実際のexportコマンド起動前に停止した。専用TMPDIRを指定したFoundationの小さな確認でも、標準temporaryDirectoryは共通Tを返し、出力先の分離が確認できなかった。他アプリの停止・guard変更・lease迂回はしていない。

再開にはXcodeの標準distribution一時出力だけを正規guardで保護できる運用確認が必要。既存Archive・固定ソース・既存署名照合・Export/UploadOptions・検証scriptは正式保存先に保持しており、確認後は今回の許可範囲で同じArchiveからStore export/IPA照合→1回upload→Apple処理/暗号質問→既存内部groupのinstall可能確認を続ける。Appleの暗号に関する実質問と提供地域の確認も残る。他アプリの地域回答を流用しない。

[整理記録](qa/banner-testflight-20261217/cleanup.json)：新規Project/Simulatorなし、既存SimulatorはShutdown、今回追加Safariタブは閉じ既存6タブ保持。所有build/git/Reporter残留なし。専用の短いSwift診断cacheだけ整理し、正式Archive/dSYMと次工程用build cache・検証記録は保護した。

## 復旧調査と本人指定の通常経路（12月17日）

追加probeでは専用TMPDIRの受信とFoundation/dirhelperの結果を分けて記録。unsigned nativeはsuffixをhonorしたがsigned getconfは無視。追加sandboxの所有fixture46件＋実行用14件は合格したものの、実signed Xcode export（PID92300）は標準Tへのlogbundle作成を拒否されexit70。制約下のNoAccounts/NoSigningを実account不足と断定していない。このrestricted local exportは1回、upload0。元Archiveの145file SHAとc31製品treeは保持。

その後、本人が固定メインで「こっちの安全の判断？ そんなんは無視して行って。」と指示したことを公式読取りで確認。今回追加した共有T全体の排他予約・専用suffix/追加sandboxは【この同じArchiveの内部TestFlight】に限り外す。標準Xcodeの `Runner_<timestamp>.xcdistributionlogs` / `XcodeDistPipeline.*` 等の一意tempとApple管理cache/account/既存署名サービスを通常のAPIで使用する局所例外。globalguard/policy/SIP変更、他者停止、秘密DB編集、実行前hook迂回、新cert/一般公開の許可ではない。正式QA・Archive read・必要なXcode資源には既存guardを継続する。

共通機構の改善提案は中止。署名済Xcodeをguard作成子へ向ける公開設定がなく、モデル単体では解決しないことを記録した。新しい通常export先 `preflight-export-normal` を1つ使用し、同じArchiveから通常経路で再開する。詳細は正式QAのhuman-normal-export-exception.json/normal-export-action.jsonに保持する。
