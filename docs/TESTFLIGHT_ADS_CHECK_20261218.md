# TestFlightの広告表示調査（2026-12-18）

仕事キー `oshaberi-testflight-ads-check-20261218`。本人からバナー・保存後全画面・キャラ解放の全3種が表示されないと申告。①が送信済み現物と管理画面を読み取り、②のドット絵工房比較を統合した。新しい採番・Archive・配布・外部広告設定変更は行わない。

## 確認結果と限界

**送信済み15の広告IDは本アプリの本番3枠と一致し、今回開き直したAdMobのiOS登録は「準備完了」「広告配信を有効化」だった。** 管理画面の状態から本人端末のSDK要求・load・impression成功までは推定できない。使用中build番号と実端末のSDKエラーは未取得であり、全3種が表示されない実原因は未特定。no-fill、ネットワーク、同意、審査を根拠なく原因としない。

| 実送信物 | App ID | バナー / 全画面 / 報酬の末尾 | native SDK |
|---|---|---|---|
| 1.0.3 (14)、固定source `c31a500` | Googleサンプル `3940256099942544~1458002511` | `2934735716` / `4411468910` / `1712485313` | GMA 13.13.0 / UMP 3.1.0 |
| 1.0.3 (15)、固定source `2ee044c` | 本アプリ `2833241675946579~6946681711` | `3654303967` / `7593970431` / `9583050974` | GMA 13.13.0 / UMP 3.1.0 |

[両IPAのSHA・plist・AOT再照合](qa/ad-check-20261218/artifacts.json)。15の3枠は旧Expo設定・Flutter設定・今回のAdMob実画面と一致。通常Release15はpremium試験defineなしで、保存済みdebug設定のenabledだけでは広告を停止しない。今回の変更前は、広告3ファイルが15の固定sourceと最新 `de272d4` で同一だった。

[AdMob読取り記録](qa/ad-check-20261218/admob-observation.json)。本アプリiOS／Store ID `6785041220` に絞った3枠を照合。バナー自動更新は選択中「Google による最適化」、全画面と報酬の管理上限は「上限なし」。古いAndroid絞込みtabのcached「準備中」を今回のiOS現況に転用していない。設定画面は読み取り後Cancelし、専用tabを閉じた。本人のテスト端末登録は申告を継承し、こちらで実機確認済みとはしない。

同じ15は21:30 JSTに「テスト中」・既存Team (Expo) group1件・内部tester1名を確認。[内部提供確認](qa/ad-check-20261218/asc-build15-confirmed.json)。07:27の未反映は履歴として残し、[TestFlight台帳](TESTFLIGHT_20261218.md)を更新した。管理上の利用可能と本人の実インストールを区別する。追加uploadやgroup/tester変更はしていない。

## コードで確認した問題と修正

全3種に共通するSDK初期化は12秒で打ち切っていた。[Google公式の初期化説明](https://developers.google.com/admob/flutter/quick-start)は完了または30秒としているため、独自の打切りを35秒へ変更した。35秒はbridge遅延を含む本アプリの有限watchdog値で、Googleの指定値ではない。並行初期化の共有と失敗後の再実行を保つ。本人端末で12秒超になった証拠はなく、この問題を今回の実原因と断定しない。

バナーはinitStateで1回要求し、初期化失敗・load失敗後に同じwidgetが残ると再要求がなかった。失敗した広告を破棄し、30秒間隔・初回の後に最大3回だけ復帰を試す。背景／入力popup非表示中は要求せず、前景・popup復帰時に不足する広告を回復する。読み込み中の重複要求、古いowner／権利epochのcallback、破棄後のtimerを防ぐ。表示済みAdWidgetを外してからnative広告を破棄する。

30秒は本アプリが選んだ再試行間隔。[Googleのバナー説明](https://developers.google.com/admob/flutter/banner)にあるSDK自動更新を置き換えず、正常load後はアプリtimerを止める。今回の復帰対象は失敗して破棄済み、または初期化できずnative広告を持たない状態だけ。固定320×50、予約50、navとの区切り25、最下部SafeAreaを保持する。

| 形式 | 維持する表示条件 |
|---|---|
| バナー | 幅320未満は縮小・切取りせず予約枠だけ。入力popup／keyboard中はAdWidgetを外し、成功済みnative広告は保持 |
| 保存後全画面 | 保存後ホーム帰還時だけ、当日最大1回。実表示時だけmark。準備不足・失敗はskip。load後も前景・帰還owner・権利を照合 |
| キャラ解放の報酬 | 本人の広告を見る操作からだけ。実earned callback以外で権利を作らず、timeout・失敗で付与しない |

通常NPA request、各load15秒、帰還側待機1.5秒、全画面終了待機3分は今回変えていない。初期化の改善は全3種、有限再試行はバナーだけに適用し、全画面や報酬を背景で繰り返し表示する処理を追加していない。

## ドット絵工房から参照した範囲

②のread-only比較は日記 `de272d4` と正式次期環境 `/Users/nishiyama/Projects/PixelArtEditor-next` の `59b942db`。`docs/AD_DELIVERY_DIAGNOSTICS_20261130.md`には、本番unitのGoogleテスト広告で初回code5 timeout、後の再要求でload/impressionへ復帰した記録がある。日記にも同じ実エラーが出たとは扱わない。`lib/monetization/banner_session.dart`の再照合／世代破棄／detach後disposeを参考に、日記の既存owner・epochへ合わせた有限復帰にした。

Dotのfirst-public広告停止、販売guard、`IOS_AD_PRIVACY_VERIFIED`や固有の同意経路はコピーしていない。request/load/impression/failureの段階を分ける考え方を引き継ぐ。実エラー取得時は既知domain/codeと標準理由に絞り、本人本文・端末識別子・応答全文・responseID・同意文字列を公開記録へ持ち込まない。[Googleのエラー説明](https://developers.google.com/admob/flutter/ad-load-errors)に沿って実SDKエラーで次の原因調査を行う。

Flutter表示の比較では、Dot Build41の`TRANSIENT_UI_INTERLOCKS.md`／`steady_button_style.dart`は処理中disabled時も色・枠・寸法を保つ修正であり、Engineのglyph欠け対策ではない。日記の33msの余分な質問表示は既存 `de272d4` で修正済み、未配布。今回もSDK／renderer更新、全100画像先読み、無差別RepaintBoundary追加はしていない。

## 残る確認

両IPAはSKAdNetworkItemsとATT用途文を持たない。NPA requestを使いATT要求は実装していない。[iOS公式導入説明](https://developers.google.com/admob/ios/quick-start)のSKAdNetwork設定との差分は構成課題として記録するが、全3種不表示の原因と確定していない。ATT必須、UMPを足せば直るとも断定せず、今回plistや同意・追跡方針を変更していない。

本人の使用build番号、同じ端末でのSDK初期化／各形式loadの実エラー、実表示は未確認。今回の修正も保存待ち表示修正も送信済み15には含まれない。新TestFlightは当回未依頼であり、採番・署名・再配布は行わない。実機音声、公開版更新移行、Android実動作の未確認は継承する。

## 検証・整理

競合解消後に正式SDKを取得し、3ファイルを整形した。初回の失敗はmock内の非同期検査競合と描画停止中の画面検査。expectSyncと描画可能なinactiveでの検査に修正し、paused中の要求抑止も検査した。[関連6ファイル53件](qa/ad-check-20261218/final.log)が合格。波括弧の指摘2件を直して[静的解析](qa/ad-check-20261218/analyze.log)も問題なし。SDKを解放し専用空tmpを整理した。実機効果は未確認、未配布。

### 前回停止時の履歴（解消済み）

SDK guard PID98675／terminal90971は21:26:46〜22:26:46 JSTの同一invocationで最大60分待機し、SDK未取得のままexit74で終了した。最後に確認した競合は正式次期ドット絵工房のPID93460／21:18:26開始の有効leaseで、他task停止・lock迂回・待機の無限再発行はしていない。**format・test・analyzeは未実行、合格件数0。** 20秒のmock初期化、初回初期化失敗、失敗後復帰／回数上限／背景／popup／狭幅の新規7ケースは作成済みだが未実行である。

修正案はローカル3ファイルの未commit差分と私有QAの `proposed-recovery.patch`／SHAで保全し、push済みの確認記録と検証済み製品を区別する。[停止時の事実と再開条件](qa/ad-check-20261218/validation-deferred.json)。実際のSDK正常解放後、guardを取得してformat、関連6ファイルの回帰、analyze、製品差分の通常保存を行う承認済み作業が残る。追加承認や本人の手動再開を必要条件にしない。

新Project／worktree／Simulator／serverは作成していない。正式repoとSDKを再利用し、私有QAは `/Users/nishiyama/Library/Developer/OshaberiNikkiQA/ad-check-20261218-01a280cf`。AdMobの個人情報を含む実画面とAXは私有QAだけに保全する。正式IPA／Archive／dSYM、本人の日記・Simulator状態、素材原本、保護v1六差分は保持する。

専用のSDK待機は期限終了。保護v1六差分は終了時にもSHA一致。新しい実行環境や不要な中間物はなく、専用AdMob tabは閉じ、正式証跡と継続に必要な修正案を保持する。
