# おしゃべり日記の月額プラン

## 本人用ストア購入テスト（2026-12-20）

今回の本人依頼 oshaberi-store-test-20261220 はストア経由のテスト購入・復元・管理が対象。旧疑似版の owner-testflight.json と分け、本人用に OSHABERI_OWNER_STORE_TEST と OSHABERI_RC_SANDBOX を指定し、通常販売を無効にする。右上のスイッチは特典の試用だけを変更し、ストアの権利と操作は維持する。従来の「本人用は疑似購入のみ」は旧版に限る。

Android 1.0.3 (9) は本人限定の内部テスト用。Playライセンステスター指定と本人アカウントの照合が必要。通常決済が出た場合はキャンセルする。iOSは内部専用TestFlightのApple Sandboxで、配布時に store モードで検証する。通常販売、一般公開、実課金の許可には広げない。[構成と検証手順](qa/store-test-20261220/README.md)

2026年12月19日時点で通常販売は停止中。製品コードと設定・登録・実取引の確認範囲を区別する。

## 商品と権利

固定メインの管理画面確認による登録値。RevenueCatの本作専用プロジェクト e1e5ad37 で entitlement は premium、offering は default、package は $rc_monthly。Appleは com.daitaina.oshaberi-nikki の oshaberi_premium_monthly（グループ22723596、商品6849222098）。日本限定、月額300円、適格初回1か月無料。Googleは com.daitaina.oshaberinikki の premium_monthly、基本プラン monthly、オファー free-trial-1month。RevenueCat上の割当済み。Google Play側の商品作成はAAB待ち。

ドット絵工房のRevenueCat購読実装と資料を参照し、本作の公開クライアントだけを使う。purchases_flutter 12.1.0 が取引を完了する。既存の広告・入力・保存処理には購入情報やレシートを保存しない。日記・音声・メール・端末広告IDを購読者属性として送らない。プライバシーポリシーや各ストアでのデータ申告は公開前に実際のSDKと照合する。

## ビルドの使い分け

- 通常のビルドにはキーを同梱せず、販売フラグも既定false。未設定・他作品の公開キー・不正な組合せで購入しない。将来の通常販売には別途本人の承認、本作用のOS別公開キー、Releaseの OSHABERI_SALES_ENABLED 指定が必要。この回は販売を開始しない。
- ローカルの加入テストは開発版または下記の本人用内部設定のみ。実ストア試験や販売指定と混ぜない。設定のON/OFFをストアの購入証明に使わない。
- 内部試験の定義はGit外の /Users/nishiyama/Library/Developer/OshaberiNikkiQA/billing-20261219-01a280cf/sandbox.json に保存。所有者のみ読書きでき、両OSの公開クライアントキー、OSHABERI_RC_SANDBOX=true、OSHABERI_SALES_ENABLED=false を含む。次回はDebugまたはProfileに --dart-define-from-file でこのファイルを渡す。ReleaseではSandbox指定を拒否する。OSごとに本作の公開キーと指紋を照合する。秘密APIキー・ストア署名鍵は含めない。
- iOSはApple Sandboxアカウントを使用する。Androidの購入はGoogle Playの商品と対象ライセンステスターを確認した場合だけ OSHABERI_PLAY_LICENSE_TESTER を追加指定する。これはビルド側の確認で、GoogleアカウントがライセンステスターかをSDKから保証するものではない。定義ファイルだけではAndroidの注文を開始しない。実際のテスト決済表示を確認するまで決済を確定しない。
- 署名や配布を伴わない設定テストは flutter_app で下記を実行する。実機・実ストアへの接続は行わない。

```sh
flutter test --dart-define-from-file=/Users/nishiyama/Library/Developer/OshaberiNikkiQA/billing-20261219-01a280cf/sandbox.json test/subscription_test.dart
```

## 本人用内部TestFlight

本人からその回の配布指示を受けた場合に限る。Flutterアプリ直下を作業場所とし、既存のguard・対象アプリと採番の照合・通常の署名手順を維持する。下のコマンド自体はArchive作成や送信を行わない。

1. [専用設定](../flutter_app/config/owner-testflight.json)を使用する。OSHABERI_INTERNAL_TESTFLIGHT と OSHABERI_PREMIUM_TEST は両方true、販売とSandboxは両方false。ストアキーは指定しない。実際の申込状態を読み書きしない。シミュレーションがOFFでもアプリ内から実購入には進まない。
2. 承認済みの版番号をソースと照合した上で、通常のRelease設定生成に専用設定を渡す。別の設定生成で上書きしない。既存手順にビルド名や番号の引数があれば同じ承認済みの値を使う。

```sh
flutter build ios --release --config-only --no-codesign --no-pub --dart-define-from-file=config/owner-testflight.json
flutter test --no-pub --concurrency=1 --dart-define-from-file=config/owner-testflight.json test/terms_test.dart test/premium_test.dart test/subscription_test.dart
```

3. Xcodeで実際に使用するGenerated.xcconfigのDART_DEFINESとReleaseのビルド設定が一致することを確認する。Archive後は通常の署名・UUID・広告・ATT・候補数等の検査も続ける。ビルド16用のスイッチ不在判定を流用しない。以下の各変数は今回の実ファイルを指定する。検証はビルド番号とアプリID、内部専用フラグ、arm64の2つの画面識別子を照合する。Archiveでは内部限定フラグの確定前なので、必ず署名済みIPAでも照合する。

```sh
python3 -B tool/verify_premium_release.py owner --archive "$ARCHIVE"
python3 -B tool/verify_premium_release.py owner --ipa "$EXPORTED_IPA"
python3 -B tool/verify_premium_release.py owner --ipa "$UPLOAD_IPA"
```

4. OrganizerではTestFlight internal testing onlyとシンボルをON、自動採番をOFFにする。送信前にレビュー段階の実IPAを確認し、不合格なら送信しない。既存本人グループだけに提供する。テスト案内には課金なしの確認と右上スイッチで戻せることを明記する。本人端末の操作は行わない。
5. 生成設定を専用指定なしの元のRelease設定に戻し、テスト指定がないことを確認する。現行の販売停止中の通常版では上記検証のモードを `public` にして両方の画面識別子がないことを確認する。通常版では保存済みのテストONも無効。将来の販売開始には別途本人の指示が必要。

[現行の表示と検証記録](qa/owner-premium-20261219/README.md)

## 利用中の処理

ストアが返す月額商品の金額、通貨、期間、商品IDを照合する。Appleは無料期間と適格性を確認し、Googleは実際に提示された基本プランと無料期間の価格段階から購入する選択肢を決める。価格と試用資格が購入直前に変わった場合は再表示し、再操作を待つ。保留中は再注文させない。復元で有効な購入がないと確認できた場合のみ、利用者がストアでの却下・取消を明示確認して保留を解除できる。解除だけで注文は開始しない。購入・復元は本人操作のみ。ストア管理先はAppleの購読一覧と本作のGoogle Play定期購入ページに限定する。

起動時の照会未完了や照会失敗時は選択キャラを代替キャラで上書きしない。起動、復帰、プラン表示、SDK通知、期限到達、購入・復元で再評価する。SDKキャッシュを無効化した照会を使い、署名検証済みの全体と該当権利だけを採用する。端末時刻との許容幅は照会開始の2分前から受信時の1分後まで。前の採用時刻より古い応答を拒否し、同一秒の応答は許容する。匿名利用者の変更で停止する。Sandboxと本番の取引を分ける。解約後は有効期限まで、返金・失効で停止、猶予期間は照合できた期限で判定する。同一プロセスの通信失敗時は検証済みの有効期限と確認後72時間の短い方まで。再起動後は保存値だけで開放しない。

有効な間はバナー・全画面・報酬広告を抑止し、全20キャラと追加25配色を許可する。失効後は元の無料配色と通常キャラ権利を再評価する。既存の永久解放・7日間の広告報酬・過去日記・下書きは購読権利から分離する。

## 検証記録

[Flutterテスト](qa/billing-20261219/tests.log) ／ [内部用定義でのテスト](qa/billing-20261219/sandbox-tests.log) ／ [静的解析](qa/billing-20261219/analyze.log) ／ [ネイティブ検証](qa/billing-20261219/native.log)

AndroidはFlutterのRelease用設定を再生成し、通常Gradleのマニフェスト、KotlinとJavaを検証。Google Play Billing 9.1.0、API 24以上、1.0.3 (8)。古いデバッグ用の登録クラスをそのまま使うと integration_test 参照が残るため、Release設定を再生成する際はpub処理を省略しない。iOS採番は1.0.3 (15)のまま。iOSはSwiftPMの依存固定とarm64 Simulator向けのpurchases_flutter・url_launcher_iosのコンパイルまで。HybridCommonの未処理PrivacyInfo警告があり、RevenueCat本体の生成bundleに同じUserDefaults用途CA92.1が含まれることを確認した。最終Archiveの照合は未実施。

署名、AAB作成・アップロード、実機、実ストア取引、実広告、公開版の上書き移行は未検証。署名再開時の照合対象はPlayの「アップロード鍵」の証明書。旧Expoの既存鍵を使用し、新規作成やdebug代用はしない。

参考資料は[RevenueCatの署名検証](https://www.revenuecat.com/docs/customers/trusted-entitlements)、[無料体験とオファー](https://www.revenuecat.com/docs/subscription-guidance/subscription-offers)、[Appleの定期購読](https://developer.apple.com/app-store/subscriptions/)、[Google Playの定期購入](https://developer.android.com/google/play/billing/subscriptions)。
