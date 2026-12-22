# 既存本番AdMob IDへの切替

## 配布チェックリスト

2026-12-22 本人指定。iOS・Androidの次期版ごとにこの表を複製して証跡を残す。古いビルドの記録を現在の確認に流用しない。対象はアプリ・OS・バージョンの組合せ。同版ならビルド番号、端末、配布先が違っても全ビルドが対象になる。コードの本番App ID・バナー・全画面・報酬ID、既存の端末登録を維持する。設定だけでテスト広告の実表示を断定しない。

- [ ] **開発中**　ストアの公開版と次期版を照合する。既に公開中の同版ではONにせず、次期版のバージョンを分ける。登録可能になり次第、AdMobの「設定」→「テスト用アプリ」で対象版を登録してONにし、再読込で確認する。
- [ ] **実機広告テスト前**　画面を再読込し、アプリ、OS、版とONを再確認する。未確認のまま実広告を試さない。新しい起動・新規要求で無料時のバナー、保存後全画面、報酬の各テスト表示を区別して記録する。実広告はクリックしない。
- [ ] **本番審査提出前**　対象版全体の広告テストを終了してOFFにする。再読込後に同じ行のOFFを確認する。以降、同版のTestFlight・内部テストを含め本番の広告配信に戻るため、広告テストを再開しない。テストを続ける場合は別バージョンを使う。
- [ ] **公開前**　対象のアプリ、OS、版とOFFを管理画面の再読込後に再照合する。自動公開の場合は公開設定を確定する前にも照合する。

ログイン切れ・対象不明・登録不能・切替未反映などで確認できない場合は「未確認」として理由を報告し、本番審査提出・公開を進めない。解除操作の受付だけではOFF確認にならない。管理画面の操作と配布の許可は別に扱う。

| 段階 | アプリ・OS | バージョン（ビルドは参考） | 確認日時・タイムゾーン | 再読込後の実効状態 | 証跡・未確認理由 |
|---|---|---|---|---|---|
| 開発中 | | | | 未確認 | |
| 実機広告テスト前 | | | | 未確認 | |
| 本番審査提出前 | | | | 未確認 | |
| 公開前 | | | | 未確認 | |

[Google公式の設定手順と制限](https://support.google.com/admob/answer/17080939?hl=ja)によると、ONの期間は対象版が収益化されず、過去24時間の収益が10米ドルを超える対象では有効化できない。

仕事キー `oshaberi-admob-production-20261217`。本人の固定メイン最新指示を公式読取りで確認し、Release構成のみ既存本アプリの本番IDへコード切替。以前のサンプル限定はBuild14時点の履歴とし、この追加許可を優先する。本人端末はテストデバイス登録済み・審査済みとの本人申告。実広告をこちらで表示/操作してはいない。

| 種類 | iOS | Android |
|---|---|---|
| App | ca-app-pub-2833241675946579~6946681711 | ca-app-pub-2833241675946579~8381649947 |
| banner | ca-app-pub-2833241675946579/3654303967 | ca-app-pub-2833241675946579/8906630640 |
| interstitial | ca-app-pub-2833241675946579/7593970431 | ca-app-pub-2833241675946579/9675384460 |
| reward | ca-app-pub-2833241675946579/9583050974 | ca-app-pub-2833241675946579/7068568270 |

App IDは旧app.json、unit IDは旧src/constants/adUnits.tsから照合。AdUnitsはkReleaseModeだけで本番を選び、debug/profile/Flutter testは公式sampleを使用。iOSはRunner各構成のADMOB_APP_ID、AndroidはbuildTypesのmanifest placeholderを使い、ネイティブApp IDとDart unitの選択を一致させる。iOS SimulatorのApp IDは構成にかかわらずsample。Simulator/emulatorは[Google SDKが自動テストデバイス扱い](https://developers.google.com/admob/flutter/test-ads)する。新広告枠や本人端末IDのハードコードは追加しない。

配置・旧保存/移行・音声コードは変更しない。一般App Store公開/Android配布・新cert/account・広告クリック/実購入・本人端末操作は範囲外。Build14 Archive/IPA/dSYM/受付は保護。

本人の訂正「テストフライトへ配布してとは言っていません」を公式読取りで確認した。今回の依頼はコード切替/関連検証/feature branchの通常commit/pushまで。こちらが広げたTestFlight更新とログイン依頼を取り消し、追加認証依頼をしない。今回の採番変更・新Archive・新署名・送信・ASC設定変更はすべて0回。pubspecは1.0.3+14のまま。既存Build14はサンプルIDの配布版として保持する。今回の切替が配布済みとは報告しない。共有SDKの同一guard待機から取得し、関連する構成検証を完了した。

恒久ルールはAGENTS.md/WORKFLOW.md冒頭に明記。TestFlight作成/更新は当回の本人の明示指示がある場合だけ行い、広告本番ID利用の指示から推定せず、以前の配布許可も持ち越さない。今回のコード検証にASC再ログインは不要。

## 検証と保存結果

[解析](qa/admob-production-20261217/analyze.log)は問題なし。[関連9件](qa/admob-production-20261217/tests.log)合格。Releaseの3形式×2OSのunitを旧Expoの実ファイルから照合し、実際のFlutter test構成でsample選択を確認。SDK channelの初期化失敗/報酬load例外/全画面load例外と、バナーload/fail/再生成/4タブ、280/320幅・拡大文字、入力route/keyboardを検証した。保存/移行/音声の製品コードは変更していない。

[Xcode/Gradleの実解決値](qa/admob-production-20261217/native-config.json)：iOS Debug/Profile/ReleaseのiphoneosとDebug/Releaseのiphonesimulatorの計5構成、Androidのdebug/releaseのマージ済みmanifestを照合。ReleaseのApp IDは旧app.jsonとも一致した。ローカル構成確認のみで、アプリ起動・広告リクエスト/クリックはなし。Android manifest確認は既存JDK/SDKとoffline Gradleで実施し、SDKや依存を更新していない。

[検証台帳](qa/admob-production-20261217/validation.json)。共有SDKはドット絵工房②の正規lease解放後、同一待機guardで取得して検証した。規約を先行commit 2dacaf1で保存・GitHub読戻しし、コードと記録も既存feature branchへ通常commit/pushする。pubspec1.0.3+14は変更していない。**今回の本番ID切替はコード上の変更で、既存TestFlight 1.0.3（14）は公式サンプルIDのまま。更新配布はしていない。**

[整理](qa/admob-production-20261217/cleanup.json)：新規Project/Simulatorなし。今回の構成確認だけに作った262,181 bytesのDerivedDataと4つの空SwiftPM lockを含む専用TMPDIRは、所有/内容/開放を確認し必要な記録を保全後に整理。検証guardは終了し、所有build/git/Reporter残留候補なし。通常cacheとBuild14正式成果物を保護し、他task/本人のXcodeやSafariは停止していない。

## AndroidのAdMobセットアップ・Play連携（2026-12-17）

本人が開いているAdMobの操作を明示許可し、作業②が既存Android App ID `ca-app-pub-2833241675946579~8381649947` をGoogle Playのpackage `com.daitaina.oshaberinikki` と連携しました。セットアップ完了表示、対象1件と既存広告ユニット3件の保持を確認。Play連携に伴いAdMob表示名は「おしゃべり日記帳」になっています。

現在の画面状態は「準備中・審査中・広告配信制限」。画面の案内は通常2〜3日です。セットアップ未完了は解消しましたが、Google審査や配信制限の解除は未確認です。個別app-ads.txt失敗は表示されていませんでした。公式read_threadの作業②turn `01a283e2-c7d1-77b2-bd6b-d0e677066383` の完了結果を①が確認して記録しました。

新App ID・広告枠の作成、製品コード/SDK/採番/ビルド/配布/決済/CMPの変更はありません。コンソール画面は個人情報等を含み得るためpublic repoへ掲載せず、必要な証跡を②のローカル保存先に保持しています。
