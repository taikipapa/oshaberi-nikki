# おしゃべり日記 1.0.3（18）本人用内部TestFlight

2026年12月19日17時00分45秒（日本時間）にAppleが[送信を受付](receipt.json)。送信は1回。再送しない。製品コミット 3121367afefb263692945ecac64f87c7819fb7a1 のリモート一致を確認してArchiveした。17はXcodeの受付履歴を確認。既存Chromeの本作管理画面はログイン画面へ戻り、残るSandboxタブは別作の未保存入力があるため保持した。17と18のApple処理完了、輸出コンプライアンス、Team (Expo)での提供は未確認。[日本語のテスト内容](what-to-test-ja.txt)は手元に保存し、登録は未確認。

[実Release設定](active-settings.json)、[Archive](owner-archive.json)、[内部限定書き出し](owner-export.json)、[送信直前の実IPA](owner-upload.json)で本人用設定を検証。加入スイッチと課金なしの確認を検出し、販売とSandboxは無効。関連35テスト成功。[実送信IPA](signed-ipa.json)は77,203,377バイト。既存証明書・署名・arm64・UUIDとコード領域の一致、52体のWebP260枚の全ハッシュと原画PNG非混入、5,252候補、広告とATTを照合。警告は2027年4月からのiOS 27 SDK要件とGoogleMobileAds・UserMessagingPlatformのdSYM不足。自作部分等4組のシンボルを保持。

形式3に移行した後は旧形式のビルドへ戻さず、アプリや日記を削除しない。Androidは8のまま。通常用の生成設定への復帰を確認した。正式Archive、署名済みIPA、実送信IPA、シンボル、検証記録を保全し、専用展開・ビルド一時領域と使用終了済み送信領域を整理。外部配信・実機操作・実購入なし。
