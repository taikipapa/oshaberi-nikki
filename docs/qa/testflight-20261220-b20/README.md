# おしゃべり日記 iOS 1.0.3 (20) の受付記録

2026-12-20 17:40:21 JST、Apple ID 6785041220 に1回送信し、Xcode の結果は Uploaded with warnings、受付エラー0件。重複送信禁止。Appleの処理完了とテスターへの提供は未確認。

固定メインの本人指示 01a2928f-4538-71d2-8d7f-78fb403286e2 で再開。oshaberi-testflight-20-rc-resume の対象は 6c7a53d47df02a3f01020b76d3950dc566b611df。中断した成果物は使わず17:32の新規Archiveを使用。既存のApple Distribution署名、App Store Connect用プロファイル、arm64、デバッグ不可、内部限定なし、自動採番なし、シンボル送信あり。実機合格後に同じビルドを審査に使う予定。審査提出・公開・外部テスト・Android操作は行っていない。

## 検証

- Flutter静的解析は問題なし。全375テスト合格。起動対策、日記の移行保護、任意の暗号化バックアップと注意書きを含む。実機の購入・復元は未検証。
- Release設定、Archive、書き出しIPA、送信直前の実IPAで通常販売を有効化し、強制Sandboxと手動加入テスト画面を除外。TestFlightではAppleの環境判定に従う。実広告・ATT、WebP 260枚、通常セリフ5,252件、本人確認の説明、バックアップと購読履歴処理を確認。両IPAのiPhone・iPadアイコンは現行素材と画素一致。生成設定は通常用に復元し検査済み。
- 書き出しと送信対象の署名証明書、実行ファイルUUID、AOTコード領域は一致。アプリとエンジン等のシンボル4組を照合。SDK 26.5使用に対し2027年4月以降は27以上が必要との警告。GoogleMobileAds と UserMessagingPlatform のdSYM不足もOrganizerで確認。
- 書き出しIPA SHA-256 は 2d8f2586b0d063a50d5aa0157c3d930338e38bb76ab09b199838b2f2565b0301。実送信IPA SHA-256 は 1b717b58303afd0f367b4a1fd43658d7099175292ddab224a9c6d8f467fb46a3。
- 正式Archiveは Xcode/Archives/2026-12-20/OshaberiNikki-AppStore-20261220-b20-resume-01a280cf.xcarchive。検証記録と両IPAは ~/Library/Developer/OshaberiNikkiQA/testflight-20261220-b20-resume-01a280cf に保全。

## 受付後の確認事項

Chrome既存タブの認証切れと他作の未保存入力を保護するため、輸出設問とテスト内容は未入力。既存 Team (Expo) は送信前に本人1名。ビルド20の処理完了、同グループのみでの「テスト中」を確認する。新規ログインや再認証の依頼は行わない。

任意バックアップはOSのCryptoKit AES-GCMとCommonCrypto PBKDF2-HMAC-SHA256。両IPAのFlutterエンジンでは小文字のboringsslとTLS_AES_128_GCM_SHA256を確認。初回検査のBoringSSL大文字小文字固定による偽陰性を再照合した。従来の標準暗号・フランス非配信の指示と実際の設問・配信先を照合する。

### 日本語のテスト内容案

保存形式が変わったため、更新後は旧版へ戻さないでください。日記と下書きの引き継ぎ、保存・閲覧、通知、機内モードでの再起動、バックアップの暗号化・本人確認・復元、プレミアム購入と復元（TestFlightのSandbox）、広告とATTを確認してください。復元にはテスト用データを使い、アプリは削除しないでください。

17:42 JST時点のXcode Show Status Logは受付の1行のみ。altool --build-status は認証が必要で、Xcodeのログインを引き継げなかった。公式の既定鍵配置、環境変数の有無、プロジェクトの設定とfastlaneを確認した範囲で既存の認証済みAPI経路は見つからなかった。認証情報の抽出なし。続きは受付済み20の確認から行う。
