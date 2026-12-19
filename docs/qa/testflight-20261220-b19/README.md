# おしゃべり日記 1.0.3（19）本人用ストア購入テスト

2026年12月20日 08時57分14秒（日本時間）にAppleが[送信を受付](receipt.json)。本作6785041220の既存Teamで送信1回、受付エラー0件。再送しない。前回18までの正式ArchiveのApple受付と照合し、製品コミット 2b3a036516b3a1a52bdb3df952ff9b227dd2db19 のリモート一致を確認して作成した。Androidは9を維持した。

Xcode Organizerで確認できたのは送信受付まで。Appleの処理完了、既存Team (Expo)本人1名への提供、端末へのインストール、実際のテスト取引は未確認。[日本語テスト案内](what-to-test-ja.txt)は手元のみ。ブラウザやストアの管理画面を操作せず、外部配信・公開は行っていない。

[実Release設定](active-settings.json)でApple Sandbox有効・通常販売無効・旧疑似版指定とPlay指定なしを確認した。store モードで[Archive](store-archive.json)、[内部限定IPA](store-export.json)、[実送信IPA](store-upload.json)を検証。右上の試用スイッチとストア確認・状態表示あり、疑似購入確認なし。Apple用公開キーとStoreKit管理、WebP全260枚、5,252候補、広告とATT、既存証明書、arm64、UUID、コード領域の一致を確認した。[実送信対象](signed-ipa.json)は77,328,629バイト。

警告は2027年4月以降のiOS 27 SDK要件、GoogleMobileAdsとUserMessagingPlatformのdSYM不足。自作部分等4組のシンボルを保持した。通常Release設定に復帰し、Apple用の模擬購読テスト23件成功。正式Archive、署名済みIPA、実送信IPA、シンボル、検証記録を保全し、専用展開領域・ビルド一時領域・確認済みの送信作業領域を整理した。
