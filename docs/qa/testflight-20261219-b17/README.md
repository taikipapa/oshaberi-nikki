# おしゃべり日記 1.0.3（17）本人用内部TestFlight

製品コミット b5efbd90f81e3a104f6874e4e96aff0343398129 をpush後に照合し、同じソースから作成。2026年12月19日10時22分31秒（日本時間）にAppleが[1回の送信を受付](receipt.json)。再送しない。Chromeの既存タブで本作のTestFlight見出しまで開いたが、ビルド一覧の取得に至らず、処理完了・輸出コンプライアンス・[テスト内容](what-to-test-ja.txt)の登録・Team (Expo)の提供状態は未確認。

[本人用Release設定](active-settings.json)で関連35テスト合格。[Archive](owner-archive.json)、[署名済み書き出し](owner-export.json)、[送信直前の実IPA](owner-upload.json)でスイッチと課金なしの購入確認を検出。通常販売とSandboxは無効。[内部限定IPA](signed-ipa.json)の既存証明書、署名、arm64、Archiveとのコード領域とUUID一致、100枚と2020候補、本番広告とATTを検証。シンボル4組を保持。Xcodeの警告は2027年4月からのiOS 27 SDK要件とGoogleMobileAds・UserMessagingPlatformのdSYM不足。実機・実広告・実購入の確認はしていない。

形式3への移行後は旧ビルドに戻せない。既存日記を削除しない。Androidは8のまま。生成設定は通常Release用へ戻し、専用指定がないことを確認。正式Archive、書き出しと送信IPA、検証記録を保持し、専用展開領域と使用終了済みの送信一時領域を整理した。
