# 2026年12月18日 内部TestFlight

仕事キー `oshaberi-testflight-20261218`。固定メインの本人原文「テストフライト作成してください。」（turn `01a285e2-8a2a-71d3-b7c7-6c3574fd3d58`）を公式読取りで確認。基準製品commitは `d91c9f12026732a538c77a75cd0ab16a0dd4ae28`。全20体100透明PNG・2020候補・入力popup／保存済み閲覧／設定／新earned7日期限を含むFlutter版を、既存本人向け内部TestFlightへ提供する。

既存iOS Bundle ID `com.daitaina.oshaberi-nikki`、ASC `6785041220`、Team `C8A6C4FS4B` をアプリ自身の設定・現物と照合する。version/buildはASC最新状態の確認後に固定し、通常feature commit/push・読戻し後の同一製品treeからRelease arm64 Archiveを作る。採番前に15等を決め打ちしない。

通常Releaseの本番AdMob IDを保ち、`OSHABERI_PREMIUM_TEST` を有効にせず、通常ReleaseのSwitch非表示・試験権利無効を維持する。購入／復元は準備中。広告contentクリック／報酬視聴／実購入をagentが試験しない。

App Store Connectのbrowser sessionが期限切れだった。保存済みパスキーによる通常サインインでmacOS本人認証が必要になり、本人の画面操作を依頼した。パスワードをチャットへ求めたり、資格情報DBを読み取ったりしない。番号の照合・upload・group確認は認証後の実状態を使う。

既存のFlutter／ローカルXcode署名経路を維持し、EASや新しい証明書・Team・アプリを導入しない。内部groupは以前の「Team (Expo)」をアプリ内で実照合する。uploadを1回実行し、Apple受付・処理・必要な暗号質問・当該groupの利用可能状態を確認するまで完了と報告しない。一般公開／外部テスター追加／Android配布／本人端末操作はしない。

正式QA保存先は `/Users/nishiyama/Library/Developer/OshaberiNikkiQA/testflight-20261218-01a280cf`。Archive予定先は `/Users/nishiyama/Library/Developer/Xcode/Archives/2026-12-18/OshaberiNikki-TestFlight-20261218-01a280cf.xcarchive`。既存正式repoとSDK/cacheを再利用し、新Project／worktree／Simulatorを作らない。Build14の正式Archive／IPA／dSYM、元日記、Simulator状態、v1六差分、制作原本とstagingは保護する。通常Apple管理の一意distribution temp／account／cacheは標準APIの局所例外として扱い、globalguard／policy／hookを変更しない。

製品の回帰157件・静的解析・100PNG／2020catalogは基準commitで合格済み。今回の採番・Release構成と実アーティファクトに必要な検証を行い、過去のDebug Simulator合格をRelease／実機音声保証にしない。実音声・公開版上書き移行・Android動作と広告審査は未検証のまま明記する。
