# 本人用ストア購入テスト

## 構成と配布範囲

本人専用。一般公開・通常販売には使わない。ビルド18までの疑似購入設定は残す。今回は既存の非公開設定ファイルを K として使う。公開クライアントキーの値、署名情報、購入履歴は記録しない。

```sh
K="$HOME/Library/Developer/OshaberiNikkiQA/billing-20261219-01a280cf/sandbox.json"
flutter build appbundle --release --dart-define-from-file="$K" --dart-define=OSHABERI_OWNER_STORE_TEST=true --dart-define=OSHABERI_PLAY_LICENSE_TESTER=true
flutter build ios --release --config-only --no-codesign --build-number=19 --dart-define-from-file="$K" --dart-define=OSHABERI_OWNER_STORE_TEST=true
```

上記は別々の作業。iOSは配布担当が採番を確認してから設定する。iOSの実際のRelease設定、Archive、内部専用IPAで tool/verify_premium_release.py store を使う。旧疑似版の owner と通常版の public も維持する。Androidは Gradle の固定番号を使い、bundletool validate と dump manifest の後、tool/verify_store_bundle.py に AAB、抽出したマニフェスト、K を渡す。Release登録の再生成が必要な場合は --no-pub を付けない。

## 本人の端末で確認すること

1. Androidは本作のPlay商品・基本プラン・オファー、RevenueCatの同期、ライセンステスターと内部配信先を本人の同じアカウントで確認してからGoogle Play経由で導入する。内部配信だけでは課金を防げない。アプリからGoogleアカウントのライセンステスター資格は判別できない。必ず決済シートのテストカードを確認し、通常の支払い方法ならキャンセルする。[Google Playのテスト手順](https://developer.android.com/google/play/billing/test)
2. iOSは内部限定TestFlightのSandboxを使う。Appleの商品、契約、RevenueCat接続とテスト環境を確認する。[Appleのテスト手順](https://developer.apple.com/documentation/storekit/testing-in-app-purchases-with-sandbox)
3. 設定のプレミアムプランで「特典の試用」をOFFにし、ストア未加入を確認する。ストア価格を確認しテスト購入する。キャンセル時は権利が付かず、注文保留時は復元で照合する。購入後はストア加入中と期限を確認する。試用をON/OFFしてもストア権利は変わらない。
4. 「ストアで契約管理・解約」でiOSはStoreKitの管理画面、Androidは本作のPlay定期購入管理を開く。自動更新を止め、期限まで利用できること、失効後に試用OFFで無料に戻ることを確認する。Sandboxアカウント利用時は[Appleの管理手順](https://developer.apple.com/documentation/storekit/testing-resubscribing-from-the-subscriptions-page)も参照。
5. 未加入表示時に同じストアアカウントで「購入を復元」を押し、有効な購入のみ戻ることを確認する。確認のために日記を消したりアプリを削除したりしない。試用ONでも購入・復元を妨げず、特典の試用だけでストア加入扱いにしない。

## ローカル検証と制約

- Android 1.0.3 (9) は既存の8に続く番号。Play上の未使用確認は配布担当が行う。AABは 106,327,625 bytes、SHA-256 は 2b85a1fd09071e98a6c27e1cfa9c258ac7c6f8cfc1b4458393b8ed6133b099a9。正式な手元の保管先はリポジトリ内のGit対象外 .qa/oshaberi-1.0.3-9-owner-store.aab。通常のビルド出力とバイト一致を確認した。
- FlutterのRelease登録を再生成した。Java 17では依存プラグインのLintが List.removeLast で停止したため、Temurin 21.0.13.1+2 arm64（公開アーカイブSHA-256 48067f2b7c958ed104a9d8a5749be7d25220b0a356b4d2d1bcfaab3e16ad0b14）を対象作業内だけで使用。検査を無効化せずReleaseビルドを完了した。Java 8互換性と非推奨APIの警告あり。一時JDKとアーカイブは終了後に内容を照合し整理した。
- [bundletool 1.18.3の検証と署名照合](bundle.log)で対象パッケージ、版、課金権限、アップロード証明書、3 ABIの公開クライアントと試用・購入確認、WebP全260枚を確認した。
- [Apple用](apple.log)・[Play用](play.log)の定義で各23件、[従来の疑似版](legacy.log)で34件が通過。320×568、文字1.6倍で試用ON中のキャンセル・購入・復元と試用OFF後の管理を模擬。実決済の代替処理を使っている。[解析](analyze.log)と[通常構成の全312件](tests.log)も通過。
- iOSのStoreKit処理は既存FlutterフレームワークとiOS Simulator SDKでarm64 iOS 15向けSwift型検査を通過。設定検査は正しい3構成と誤設定5例で確認。iOSのArchive・IPA・配布用設定の実物確認は別途配布時に行う。
- ストア管理画面の操作、配信、実機購入・復元・解約、RevenueCatの実取引同期はこの作業では行っていない。AppleとGoogleのテスト登録・商品・接続が整うまでは実購入試験の完了と扱わない。
