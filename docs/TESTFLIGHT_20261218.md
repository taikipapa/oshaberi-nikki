# 2026年12月18日 内部TestFlight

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
