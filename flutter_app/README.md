# おしゃべり日記・Flutter版

Expo版を残して同じrepo内で開発する移植版です。正式作業branchは `feature/flutter-migration-20261217`。Flutter 3.50.1 stable / Dart 3.14.0を使用し、SDK更新やStore配信は行いません。

ホーム、点数・本文入力、確認・修正・保存、カレンダー・詳細・編集・削除、キャラ選択/解放、入力設定を実装しています。日本語音声はOSのSpeech APIを使い、途中結果を表示します。長時間連続認識や完全オフラインを保証しません。

旧AsyncStorageは専用native readerで読みます。iOSのmanifest/外部ファイル、AndroidのSQLite/WAL/Roomを対象とし、破損・競合は成功扱いせず原本を保持します。新保存はSHA-256付き世代ファイルで日記・設定・移行記録を同時確定します。所有fixtureの成功と公開版からの実機更新は別です。

広告はGoogle公式サンプルIDのみです。iOS/Androidの既存アプリIDは維持していますが、Store向けの更新署名は未検証です（AndroidのRelease署名は未設定）。本人端末への導入、実広告、実購入、採番、配信は今回行いません。

Codexでの実行は親repoのAGENTS.mdと `scripts/run-guarded.sh` に従い、共有SDK/pub cache/出力/端末を宣言してください。

通常の確認コマンドは `flutter pub get`、`flutter analyze`、`flutter test --no-pub`。`tool/restart_probe.dart` は専用fixture保存先に対して `seed` と `reopen` を別プロセスで実行します。

キャラのJSONと60枚の同一画像は親repoの `node tool/export_characters.mjs`、native reader/音声bridgeと設定は `python3 tool/configure_native.py`、既存アイコンのサイズ派生は `python3 tool/package_icon.py` で再生成します。原画像は変更しません。複製画像は両OSのassetsに確実に同梱するためのパッケージ用で、元画像とのSHA一致を検証します。

[仕様・検証・未確認](../docs/FLUTTER_MIGRATION.md) と [開発運用](../docs/WORKFLOW.md) を参照してください。

このMacのAndroid検証は、既存Temurin JDK17をguard内のコマンド単位の `JAVA_HOME` / `PATH` へ指定して実行した。グローバルJava/Flutter設定は変更しない。使用パス・ビルド・実画面・未確認条件は [移植台帳](../docs/FLUTTER_MIGRATION.md) と [検証記録](../docs/qa/flutter-validation-20261217/execution.json) を参照。
