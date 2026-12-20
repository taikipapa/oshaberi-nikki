# おしゃべり日記 1.0.3（19）本人用ストア購入テスト

2026年12月20日 08時57分14秒（日本時間）にAppleが[送信を受付](receipt.json)。本作6785041220の既存Teamで送信1回、受付エラー0件。再送しない。前回18までの正式ArchiveのApple受付と照合し、製品コミット 2b3a036516b3a1a52bdb3df952ff9b227dd2db19 のリモート一致を確認して作成した。Androidは9を維持した。

## Apple受付後の確認（2026年12月20日・固定メイン）

送信担当がXcode Organizerで受付を確認した後、固定メインがAppleの処理完了と以下の状態を確認した。

- 実送信IPAの Flutter.framework/Flutter に BoringSSL と TLS_AES_128_GCM_SHA256 などの識別子を確認した。本人の指定とAppleの設問を照合し、OS外の「標準的な暗号化アルゴリズム」、フランス配信予定「いいえ」を保存した。
- [日本語テスト案内の原文](what-to-test-ja.txt)を要約してAppleに保存した。ビルド19は既存 Team (Expo) で「テスト中」、本人1名を招待済み。19のインストールは未確認。ビルド18も「テスト中」で、インストールは1件。
- Android 1.0.3（9）は本人1名に内部配信済み。RevenueCatで「Valid credentials」と「Published」を確認した。Google Playは日本で月額300円・初回1か月無料が有効。Appleも日本で月額300円・初回1か月無料を確認した。
- Google Playの更新・解約通知をRevenueCatに送るための権限付与は保留。両OSとも実際のテスト購入・復元・解約は未確認。

## 送信時の検証

[実Release設定](active-settings.json)でApple Sandbox有効・通常販売無効・旧疑似版指定とPlay指定なしを確認した。store モードで[Archive](store-archive.json)、[内部限定IPA](store-export.json)、[実送信IPA](store-upload.json)を検証。右上の試用スイッチとストア確認・状態表示あり、疑似購入確認なし。Apple用公開キーとStoreKit管理、WebP全260枚、5,252候補、広告とATT、既存証明書、arm64、UUID、コード領域の一致を確認した。[実送信対象](signed-ipa.json)は77,328,629バイト。

警告は2027年4月以降のiOS 27 SDK要件、GoogleMobileAdsとUserMessagingPlatformのdSYM不足。自作部分等4組のシンボルを保持した。通常Release設定に復帰し、Apple用の模擬購読テスト23件成功。正式Archive、署名済みIPA、実送信IPA、シンボル、検証記録を保全し、専用展開領域・ビルド一時領域・確認済みの送信作業領域を整理した。
