# iOS 1.0.4（26）Apple受付記録

2026-12-22 13:47:13 JST に Apple が1回のアップロードを受付。エラー0件。再送しない。

- 基準は 38052f06611f3bcda156a29e5fdbfa29208dc2d2。[バックアップ5項目の障害試験](../backup-recovery-20261222/README.md)、Flutter全506件、静的解析、iOS型検査、Android Kotlinコンパイルが合格。旧未送信Archiveは保全し、13:42に新規作成したArchiveだけを使用した。
- Release実効設定と署名済み送信IPAで通常販売有効、本番広告3枠、テスト機能なし、通常配布、内部専用指定なし、自動採番なしを確認。既存のCloud Managed Apple Distribution署名、配布プロファイル、arm64、実行コード、UUID、シンボル4組、全410枚の収録画像を確認。実送信IPAのSHA-256は `acb33e8d960009641bc8fa19ed3a929cc84821208ade5a327831438a935c7ce0`。
- Xcodeは警告付きで完了した。iOS 26.5 SDKに対する2027年4月からのSDK 27要件予告と、GoogleMobileAdsおよびUserMessagingPlatformのdSYM警告。アプリ自体のシンボルと区別する。
- 受付時点で既存Chromeがログイン画面に戻ったため、新規ログインは行っていない。Apple側の処理完了、暗号化回答、[日本語テスト内容](what-to-test-ja.txt)の保存、Team (Expo) 本人1名でのテスト中表示は未確認。再開は同じ26の確認から。本人実機でのインストール・動作確認、審査提出、公開、外部テスト、Android配布は行っていない。
