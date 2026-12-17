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
