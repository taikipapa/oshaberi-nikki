# 既存本番AdMob IDへの切替

仕事キー `oshaberi-admob-production-20261217`。本人の固定メイン最新指示を公式読取りで確認し、Release構成のみ既存本アプリの本番IDへコード切替。以前のサンプル限定はBuild14時点の履歴とし、この追加許可を優先する。本人端末はテストデバイス登録済み・審査済みとの本人申告。実広告をこちらで表示/操作してはいない。

| 種類 | iOS | Android |
|---|---|---|
| App | ca-app-pub-2833241675946579~6946681711 | ca-app-pub-2833241675946579~8381649947 |
| banner | ca-app-pub-2833241675946579/3654303967 | ca-app-pub-2833241675946579/8906630640 |
| interstitial | ca-app-pub-2833241675946579/7593970431 | ca-app-pub-2833241675946579/9675384460 |
| reward | ca-app-pub-2833241675946579/9583050974 | ca-app-pub-2833241675946579/7068568270 |

App IDは旧app.json、unit IDは旧src/constants/adUnits.tsから照合。AdUnitsはkReleaseModeだけで本番を選び、debug/profile/Flutter testは公式sampleを使用。iOSはRunner各構成のADMOB_APP_ID、AndroidはbuildTypesのmanifest placeholderを使い、ネイティブApp IDとDart unitの選択を一致させる。iOS SimulatorのApp IDは構成にかかわらずsample。Simulator/emulatorは[Google SDKが自動テストデバイス扱い](https://developers.google.com/admob/flutter/test-ads)する。新広告枠や本人端末IDのハードコードは追加しない。

配置・旧保存/移行・音声コードは変更しない。一般App Store公開/Android配布・新cert/account・広告クリック/実購入・本人端末操作は範囲外。Build14 Archive/IPA/dSYM/受付は保護。

本人の訂正「テストフライトへ配布してとは言っていません」を公式読取りで確認した。今回の依頼はコード切替/関連検証/feature branchの通常commit/pushまで。こちらが広げたTestFlight更新とログイン依頼を取り消し、追加認証依頼をしない。今回の採番変更・新Archive・新署名・送信・ASC設定変更はすべて0回。pubspecは1.0.3+14のまま。既存Build14はサンプルIDの配布版として保持する。今回の切替が配布済みとは報告しない。構成検証はSDKの同一guard待機後に続行する。

恒久ルールはAGENTS.md/WORKFLOW.md冒頭に明記。TestFlight作成/更新は当回の本人の明示指示がある場合だけ行い、広告本番ID利用の指示から推定せず、以前の配布許可も持ち越さない。今回のコード検証にASC再ログインは不要。
