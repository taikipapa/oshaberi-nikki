# おしゃべり日記の月額プラン

## 本番候補の広告確認（2026-12-22）

両OSで[AdMob配布チェックリスト](ADMOB_PRODUCTION.md#配布チェックリスト)を併用する。公開中の版と分けた次期版は登録可能になり次第ON、実機広告テスト前に再読込してONを確認。本番審査提出前にその版の全ビルドで広告テストを終了し、OFFと再読込確認を済ませ、公開前にも再確認する。対象アプリ・OS・版・日時と実効状態を記録し、確認不能なら未確認として報告し本番提出しない。OFF後は同版のTestFlight等も本番広告となる。既存の端末登録・コードの本番IDを維持する。

## 本番候補の継続要件（本人指定 2026-12-21）

着手時に本人の最新指示と継続要件を記録する。対象OS・版と基準ソース、配布先、本番転用の可否、課金、広告、テスト専用機能、今回許可された提出範囲を分けて書く。引継ぎ・不具合修正・再ビルドでも維持する。本人が「合格後は同じビルドを本番提出」と指定したら、明示変更まで本番構成を維持する。内部テストや本人限定という配布先からテスト専用構成を推定しない。これに反する過去の販売停止、本人用スイッチ、Sandbox固定、Playライセンステスター指定は当時の履歴とする。

作成前の実効設定と署名済み実送信物の両方を照合する。誤ったテスト指定・通常販売無効・本番広告や商品不一致があれば、その候補の配布を止めて権限内で是正し再検証する。本番構成と審査提出の許可は別に扱う。今回のAndroid 1.0.3（13）は12を基準に通常販売、本番広告、テスト専用機能なし。検証合格後に日本限定の製品版審査へ送信する本人許可あり。12の製品版転用は不可。

## Play本番候補の照合

flutter_app で本作用のAndroid公開クライアントと下記4設定だけを含む非公開の構成ファイルを用いる。SALES_ENABLED は true、RC_SANDBOX、OWNER_STORE_TEST、PLAY_LICENSE_TESTER は false（いずれも OSHABERI_ 接頭辞）。追加の上書き指定を付けず次の順で進める。

```sh
set -e
python3 -B tool/check_play_production.py "$PLAY_CONFIG"
flutter build appbundle --release --dart-define-from-file="$PLAY_CONFIG"
java -jar "$BUNDLETOOL" validate --bundle="$AAB"
java -jar "$BUNDLETOOL" dump manifest --bundle="$AAB" > "$MANIFEST_XML"
python3 -B tool/verify_store_bundle.py --production "$AAB" "$MANIFEST_XML" "$PLAY_CONFIG"
```

旧12の入力と署名AABがそれぞれ本番検査に失敗することも確認する。アプリID・番号・既存署名・本番広告・商品・全ABI・テストUI不在・R8を確認し、通常購入と復元、加入中の広告停止、失効後の再開を検証する。Playの商品・プラン・権利対応と日本限定設定を照合。実課金は行わない。[移行等の再監査](../tool/android_migration_test/README.md)後、同一SHA-256の候補だけを許可された範囲で送る。テスト専用を本人が明示した別案件に限り --owner-test を指定し、製品版に転用しない。

## 回線と購読の確認（2026-12-23 次回Flutter両OS）

無料プランは接続が必要。プレミアムと無料体験は最後にオンラインで確認した署名付き購読の観測日時から72時間と確認済み契約期限の早い方までオフライン利用できる。初回未確認・時刻不整合・期限到達時は接続して再試行する。通信失敗、再起動、同一観測日時の再受信では期限を更新しない。接続できていればストアだけの障害、広告の在庫切れやSDK障害で日記を止めない。記入中の切断は保存または離脱まで保護する。[確認条件と画面](qa/offline-access-20261223/README.md)

## 起動時の購読確認と日記の保護（2026-12-20 当時の記録）

起動対策の実装時点ではTestFlight 20を一時停止。その後の本人指示により[正式ビルド20](qa/testflight-20261220-b20/README.md)をAppleが受付済み。再送しない。審査提出は未実施。

同じRevenueCat利用者・OS・環境で記録を検証できる場合、確認から72時間と契約期限の早い方まで利用可。未確認時は広告・購入を止め、日記の基本機能を維持する。初回作成と通常保存は検証後に切り替え、設定だけの不具合で日記を閉め出さない。外側の保存形式2で書いた後は非対応版へ戻さない。バックアップは設計のみ。[仕様・検証範囲](qa/entry-recovery-20261220/README.md)

## iOS 1.0.3 (20) 提出候補（2026-12-20）

本人依頼 oshaberi-testflight-20-rc。今回のTestFlight → 本人のiOS実機テスト → 合格後に同一ビルドをiOS審査提出 → Androidテスト → 合格後にAndroid提出。今回の範囲は既存のTeam (Expo) 本人1名まで。審査提出・公開・外部テスト・Android変更配布は含まない。

App Store Connect通常配布を使い、内部限定フラグと自動採番を外す。iOS専用公開キーと販売有効設定だけを指定し、verify_premium_release.py appstore で検証する。iOS 16以降は検証済みAppTransaction、15はレシートの場所で環境を判定し、RevenueCatの検証済み権利と照合する。SandboxはStoreKitの検証済み有効取引も必須。手動加入や模擬購入は使わない。旧ビルドの専用設定は履歴とする。

## 商品と権利

固定メインの管理画面確認による登録値。RevenueCatの本作専用プロジェクト e1e5ad37 で entitlement は premium、offering は default、package は $rc_monthly。Appleは com.daitaina.oshaberi-nikki の oshaberi_premium_monthly（グループ22723596、商品6849222098）。日本限定、月額300円、適格初回1か月無料。Googleは com.daitaina.oshaberinikki の premium_monthly、基本プラン monthly、オファー free-trial-1month。RevenueCat上の割当済み。Google Playでも日本の月額300円・対象者の初回1か月無料を確認済み。Googleの更新通知権限は別途保留。

ドット絵工房のRevenueCat購読実装と資料を参照し、本作の公開クライアントだけを使う。purchases_flutter 12.1.0 が取引を完了する。既存の広告・入力・保存処理には購入情報やレシートを保存しない。日記・音声・メール・端末広告IDを購読者属性として送らない。プライバシーポリシーや各ストアでのデータ申告は公開前に実際のSDKと照合する。

## ストア経由のテスト（2026年12月20日改訂）【履歴・本番候補に適用しない】

購入、復元、契約管理と解約にはストアを使用する。すべての構成で手動の加入切り替えを廃止した。旧設定の enabled は権利に使わず、過去の無料配色だけを必要に応じて参照する。設定や日記を削除して試験しない。旧版の加入スイッチ付きIPA・AABは再利用しない。

1. 通常構成は販売OFF。本人用は既存の本作専用定義ファイルを使い、OSHABERI_RC_SANDBOX=true、OSHABERI_SALES_ENABLED=false と公開クライアントの一致を確認する。旧疑似版のフラグがあれば接続を拒否する。次のコマンドは模擬テスト用で、ストアで注文しない。

```sh
K="$HOME/Library/Developer/OshaberiNikkiQA/billing-20261219-01a280cf/sandbox.json"
flutter test --no-pub --concurrency=1 --dart-define-from-file="$K" --dart-define=OSHABERI_OWNER_STORE_TEST=true test/subscription_test.dart
flutter test --no-pub --concurrency=1 --dart-define-from-file="$K" --dart-define=OSHABERI_OWNER_STORE_TEST=true --dart-define=OSHABERI_PLAY_LICENSE_TESTER=true test/subscription_test.dart
```

2. 本人から配布の明示依頼がある回のみ、該当OSの上記定義をRelease設定に渡す。Appleは内部限定TestFlightとSandboxを使い、Play指定を含めない。既存 Team (Expo) 本人1名、番号自動変更なし、シンボル添付。実Releaseの DART_DEFINES を照合し、Archive、書き出しIPA、実送信対象それぞれで次の検証を行う。通常版は public モードでストア試験用UIも拒否する。専用設定の使用後は通常用に戻す。

```sh
python3 tool/verify_premium_release.py store --archive "$ARCHIVE"
python3 tool/verify_premium_release.py store --ipa "$EXPORTED_IPA"
python3 tool/verify_premium_release.py store --ipa "$UPLOAD_IPA"
```

3. Androidの本人用構成では Play 指定を必ず追加する。bundletool validate の後、同じAABから dump manifest で抽出したXMLを使い、次を実行する。通常販売用の本番取引だけを許す設定ではライセンステストの権利を確認できない。

```sh
python3 tool/verify_store_bundle.py --owner-test "$AAB" "$MANIFEST_XML" "$K"
```

4. Androidは内部テスターかつライセンステスターの本人アカウントでPlayから導入する。決済シートにテストカードが表示されることを確かめ、通常決済ならキャンセルする。Appleは本人のSandbox更新間隔を3分に設定済み。両OSとも確認画面で価格と無料期間を確認し、購入・復元・管理から自動更新停止を試す。更新ごとに最新のストア期限を確認し、解約後の期限までは特典が残り、失効後は表示中・復帰時とも無料に戻ることを確認する。アプリに固定の試験期間を設けない。

## 利用中の処理

ストアが返す月額商品の金額、通貨、期間、商品IDを照合する。Appleは無料期間と適格性を確認し、Googleは実際に提示された基本プランと無料期間の価格段階から購入する選択肢を決める。価格と試用資格が購入直前に変わった場合は再表示し、再操作を待つ。保留中は再注文させない。復元で有効な購入がないと確認できた場合のみ、利用者がストアでの却下・取消を明示確認して保留を解除できる。解除だけで注文は開始しない。購入・復元は本人操作のみ。ストア管理先はAppleの購読一覧と本作のGoogle Play定期購入ページに限定する。

起動時の照会未完了や照会失敗時は選択キャラを代替キャラで上書きしない。起動、復帰、プラン表示、SDK通知、期限到達、購入・復元で再評価する。SDKキャッシュを無効化した照会を使い、署名検証済みの全体と該当権利だけを採用する。端末時刻との許容幅は照会開始の2分前から受信時の1分後まで。前の採用時刻より古い応答を拒否し、保存済みの有料応答と同一観測日時の有料応答では確認を更新しない。匿名利用者の変更で停止する。Sandboxと本番の取引を分ける。解約後は有効期限まで、返金・失効で停止、猶予期間は照合できた期限で判定する。同一プロセスの通信失敗時は検証済みの有効期限と確認後72時間の短い方まで。再起動後は保護された履歴の利用者・環境・端末経過時間・時計・期限も照合する。

有効な間はバナー・全画面・報酬広告を抑止し、全82キャラと追加25配色を許可する。失効後は元の無料配色と通常キャラ権利を再評価する。既存の永久解放・7日間の広告報酬・過去日記・下書きは購読権利から分離する。

## 検証記録

[現行のストア限定テスト](qa/store-only-20261220/README.md)。以下は以前の構成の記録。

[Flutterテスト](qa/billing-20261219/tests.log) ／ [内部用定義でのテスト](qa/billing-20261219/sandbox-tests.log) ／ [静的解析](qa/billing-20261219/analyze.log) ／ [ネイティブ検証](qa/billing-20261219/native.log)

AndroidはFlutterのRelease用設定を再生成し、通常Gradleのマニフェスト、KotlinとJavaを検証。Google Play Billing 9.1.0、API 24以上、1.0.3 (8)。古いデバッグ用の登録クラスをそのまま使うと integration_test 参照が残るため、Release設定を再生成する際はpub処理を省略しない。iOS採番は1.0.3 (15)のまま。iOSはSwiftPMの依存固定とarm64 Simulator向けのpurchases_flutter・url_launcher_iosのコンパイルまで。HybridCommonの未処理PrivacyInfo警告があり、RevenueCat本体の生成bundleに同じUserDefaults用途CA92.1が含まれることを確認した。最終Archiveの照合は未実施。

署名、AAB作成・アップロード、実機、実ストア取引、実広告、公開版の上書き移行は未検証。署名再開時の照合対象はPlayの「アップロード鍵」の証明書。旧Expoの既存鍵を使用し、新規作成やdebug代用はしない。

参考資料は[RevenueCatの署名検証](https://www.revenuecat.com/docs/customers/trusted-entitlements)、[無料体験とオファー](https://www.revenuecat.com/docs/subscription-guidance/subscription-offers)、[Appleの定期購読](https://developer.apple.com/app-store/subscriptions/)、[Google Playの定期購入](https://developer.android.com/google/play/billing/subscriptions)。
