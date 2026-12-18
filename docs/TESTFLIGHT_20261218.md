# 2026年12月18日 内部TestFlight

## 実行結果

固定製品ソースは `2ee044c7a3f7544f5c529778e9b027388f5c912a`、版は **1.0.3 (15)**。既存Xcode Accounts／Organizer／Cloud Managedの通常経路で、同じArchiveをStore署名し、内部限定ON・symbols ON・自動採番OFFでuploadを1回実行した。新しい本人認証や証明書作成は不要だった。Safari認証を先に必須とした停止は誤りとして撤回済み。

Appleの受付と処理は完了し、実質問の暗号回答、日本語What to Test全文の保存・再読込一致まで確認した。既存内部group「Team (Expo)」は自動配信設定・本人1名を維持している。**21:30 JST、本人依頼の広告調査で同じ15を再確認し、「テスト中」・既存group1件への関連付け・内部tester1名を確認した。管理画面上の内部提供確認は完了した。** 本人端末への実インストールと広告表示は未確認。[現在の確認記録](qa/ad-check-20261218/asc-build15-confirmed.json)。新しいuploadや配布設定変更は行っていない。

[到達点の記録](qa/testflight-20261218/asc-release-result.json)／[ビルド15の実画面](qa/testflight-20261218/asc-build15-ready.png)／[既存グループの実画面](qa/testflight-20261218/asc-group-awaiting.png)／[日本語案内の保存確認](qa/testflight-20261218/notes-verified.json)。今回の再確認は同じbuild ID `93527630-c609-4f5a-a0c6-3ab611d3c2f7` の状態と既存groupの表示の読取りだけで完了し、Archive／export／uploadを繰り返していない。自動配信groupが手動選択不可になること自体は[Appleの説明](https://developer.apple.com/forums/thread/841000)にもあるが、本アプリの実際の利用可能状態をそれだけで推定しない。

以下は21:30の確認で解消した、07:27時点の履歴。

**07:27 JSTの依頼後1回の再確認でも未反映。** 15は「テスト準備完了」、既存groupは本人1名／14だけ「テスト中」、設定は「Xcodeビルドを自動配信」、15のgroup0、同groupの追加checkboxと追加buttonは無効だった。build詳細に別の開始／通知buttonや保留理由の説明は見当たらない。[再確認記録](qa/testflight-20261218/availability-final-recheck.json)と同所の実画面3枚を保存した。[Appleの状態定義](https://developer.apple.com/help/app-store-connect/reference/app-uploads/app-build-statuses)でもReady to TestとTestingは別なので、招待数1や緑色だけで内部利用可能と呼ばない。自動配信未反映という表示事実は確認できるが、一時的遅延かApple側の関連付け不整合かは未特定。設定変更・再送・本人認証要求・定期監視は追加していない。

[実Archive検証](qa/testflight-20261218/archive-verified.json)と[送信IPA検証](qa/testflight-20261218/ipa-upload-gui.json)で、Release/iphoneos/arm64、Bundle ID／番号／Team、100PNGの原本byte一致・旧60枚不在、2020候補、通常Releaseのpremium Switch不在、本番AdMob構成、fixture・本人データ非混入、主要4binary/dSYM UUID一致を確認した。基準製品の157回帰と静的解析を継承し、今回は独立unsigned Release compile・正式署名Archive・実際の送信IPAも照合した。実機音声・公開版更新移行・Android動作は未検証。

実送信IPAは208,407,054bytes、SHA-256 `58354314497e87f78b8c8ff07acd9a8392c95ddf9bb53fcf47fe55735995d9bc`。正式Archive、事前export IPA、実送信IPA、4種類のUploadSymbols、dSYMと受付証跡は下の正式QA先へ保護した。事前export IPAは別署名処理のためSHAが異なるが、AOTコード・全UUID・素材・署名leafは送信IPAと照合済み。

Xcodeの完了は「Upload completed with warnings」。iOS27 SDKの2027年4月以降の要件予告、およびGoogleMobileAds／UMPのXcode生成static stubに独立dSYMがない既存警告を記録した。主要4種類のdSYMは一致し送信symbolsも保全。Appleは本buildを受け付けており、警告だけを理由に再作成・再送・SDK更新は行わない。

新Project／worktree／Simulator／SDK／serverは作成していない。送信終了後にSDKと署名資源を解放し、所有と最後の使用を照合したIPA展開物2件と自分の正確なXcode upload pipeline／空のtask tmpだけを整理した。Build14の145fileと保護v1六差分のSHAは変わらず、本人のSimulatorアプリ／データ、通常cache、制作原本とstagingを保持している。

## 依頼と当初の準備記録

仕事キー `oshaberi-testflight-20261218`。固定メインの本人原文「テストフライト作成してください。」（turn `01a285e2-8a2a-71d3-b7c7-6c3574fd3d58`）を公式読取りで確認。基準製品commitは `d91c9f12026732a538c77a75cd0ab16a0dd4ae28`。全20体100透明PNG・2020候補・入力popup／保存済み閲覧／設定／新earned7日期限を含むFlutter版を、既存本人向け内部TestFlightへ提供する。

既存iOS Bundle ID `com.daitaina.oshaberi-nikki`、ASC `6785041220`、Team `C8A6C4FS4B` をアプリ自身の設定・現物と照合する。version/buildは本アプリ自身の利用可能な最新送信／提供記録と既存正規経路で照合して固定し、通常feature commit/push・読戻し後の同一製品treeからRelease arm64 Archiveを作る。他アプリの番号を流用しない。

通常Releaseの本番AdMob IDを保ち、`OSHABERI_PREMIUM_TEST` を有効にせず、通常ReleaseのSwitch非表示・試験権利無効を維持する。購入／復元は準備中。広告contentクリック／報酬視聴／実購入をagentが試験しない。

App Store Connectのbrowser sessionが期限切れだった。保存済みパスキーによる通常サインインでmacOS本人認証が必要になり、本人の画面操作を依頼した。このSafari認証を全工程の必須前提とした案内は本人是正により撤回。自分が開いた認証sheetをCancelし、既存Xcodeの通常経路を優先する。パスワードをチャットへ求めたり、資格情報DBを読み取ったりしない。

既存のFlutter／ローカルXcode署名経路を維持し、EASや新しい証明書・Team・アプリを導入しない。内部groupは以前の「Team (Expo)」をアプリ内で実照合する。uploadを1回実行し、Apple受付・処理・必要な暗号質問・当該groupの利用可能状態を確認するまで完了と報告しない。一般公開／外部テスター追加／Android配布／本人端末操作はしない。

正式QA保存先は `/Users/nishiyama/Library/Developer/OshaberiNikkiQA/testflight-20261218-01a280cf`。Archive予定先は `/Users/nishiyama/Library/Developer/Xcode/Archives/2026-12-18/OshaberiNikki-TestFlight-20261218-01a280cf.xcarchive`。既存正式repoとSDK/cacheを再利用し、新Project／worktree／Simulatorを作らない。Build14の正式Archive／IPA／dSYM、元日記、Simulator状態、v1六差分、制作原本とstagingは保護する。通常Apple管理の一意distribution temp／account／cacheは標準APIの局所例外として扱い、globalguard／policy／hookを変更しない。

製品の回帰157件・静的解析・100PNG／2020catalogは基準commitで合格済み。今回の採番・Release構成と実アーティファクトに必要な検証を行い、過去のDebug Simulator合格をRelease／実機音声保証にしない。実音声・公開版上書き移行・Android動作と広告審査は未検証のまま明記する。

## 本人是正後の採番と通常経路

本アプリの正式Archiveは1.0.3 (14)の1件。Archive Info.plistのDistributionsにASC6785041220／Team C8A6C4FS4B／2026-12-17のApple upload成功receipt、uploadedBuildNumber14を確認し、以前の内部group「Team (Expo)」のテスト中記録も照合した。sourceも14のため次を **1.0.3 (15)** とする。これは確認できる本アプリ自身の最新送信記録に基づき、現時点remoteに他の番号がないことを確認済みという意味ではない。Xcodeの通常配布validationとApple受付を確認する。

Safari／Chromeはfreshな本アプリURLでloginへ戻ったが、browser認証を唯一の手段にしない。既存Xcode Accounts／Organizer／Cloud Managedの成功経路から同一ArchiveをStore署名する。本人のMac認証を先に求めた停止は撤回し、準備済みhelperの唯一手段に固定した条件も根拠・照合事項の確認へ修正した。
