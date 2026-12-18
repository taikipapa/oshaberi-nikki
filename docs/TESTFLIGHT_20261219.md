# おしゃべり日記 1.0.3 (16) 内部TestFlight

2026年12月19日、監査修正1567d9aを含む製品コミット 6abbebab0bc8d2bd2a5d6846ede655edf80ee949 をRelease arm64でArchive。Apple受付の最新15と照合し、既存Cloud Managed証明書で内部専用、自動採番なし、シンボル付きで1回送信した。

[ビルド16](https://appstoreconnect.apple.com/teams/d4692217-58f1-459f-ba8d-d3f376974167/apps/6785041220/testflight/ios/f6113a6f-aa12-4da5-8352-240a252d9ffc) の処理が完了し「テスト中」。既存Team (Expo)に自動割当、内部1名、招待数1。日本のみ配信、FlutterエンジンのSecureSocketとSSL_CTX、前版と同じDartのTLS実装から標準暗号、フランス配信予定なしと回答。[テスト内容](qa/testflight-20261219/what-to-test-ja.txt)の再読込一致を確認。実機導入と実広告は未確認。

[署名済み送信IPA](qa/testflight-20261219/signed-ipa.json) と事前書き出しのUUID・AOTコード一致。charactersは画像数で20体×5表情。セリフ2020件、本番広告、ATT、通常販売OFF、加入テスト非表示を確認。[受付記録](qa/testflight-20261219/receipt.json)には2027年4月からのiOS 27 SDK要件とGoogleMobileAds・UserMessagingPlatformのdSYM不足の警告。自作部分等4組のシンボルを保存した。

正式Archive、dSYM、書き出しIPA、送信IPA、QA記録を保持。専用展開2件、ビルド用一時領域、同一性と未使用を確認した送信用一時領域を整理。既存6差分は内容一致。外部配信・一般公開・Android配布・本人端末操作なし。
