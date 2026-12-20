# バナーとダイアログの重なり防止

2026年12月20日。旧Expoの画面ではなく、Flutterの共通フッターに残るAdWidgetが[診断の暗幕と重なっていた](../ad-parity-20261220/diagnostics.png)。ルートと画面内の両Navigatorで表示中と逆遷移中のルートを追跡し、広告枠50は固定してAdWidgetだけを外す。最後のTransitionRoute.completedとキーボード余白の解消後に戻す。画面内の不透明ページは遷移終了後に通常のフッターを使う。期限内・同じ購読状態とATTのバナーを再利用する。

## 確認した経路

- 共通の監視対象は初回の引き継ぎ、日記の下書き・削除・本文入力、キャラクター詳細・解放、設定・アプリ情報・診断、テーマとプレミアム、利用規約、使い方、時刻選択、分析、バックアップ。入力は既存の事前非表示も維持。通常のタブ切替はフッターの上だけで完結する。スナックバーもScaffoldの下部メニューより上に配置する。
- ファイル選択と本人確認はルートのバックアップ画面、マイクと音声は入力ルート内。通知権限、購入・復元・管理、外部リンク・広告設定、レビューの呼び出しは終了まで個別に保護。OSの表示はアプリの非アクティブ状態にも連動。iOSレビューはOSが表示可否を決め、終了通知は取得できない。実購入やOSの全画面の実表示までは未検証。
- 全画面・報酬は閉じているダイアログを待ち、バナーを除去したフレーム後に画面の有効性を再確認。広告の自動表示条件、レビュー優先、報酬付与条件は維持。色設定などで購読状態を無条件に無効化する処理も除去。
- 回帰テストは幅320・文字1.6倍と幅390、読み込み済みの広告、入れ子・逆遷移途中・連続開閉・キーボード・ネイティブ表示の重複・ページ遷移・全画面と報酬の開始前・閉鎖後の再要求なしを検証。

## Google公式テスト広告による機能確認

通常のDebug起動。実機と本番枠の配信は未確認。iOSはiPhone Air、iOS 26.5 Simulator、ATT拒否、simctlで全画面撮影。採番前のため画像は21表記。Androidは専用Pixel 6 API 36 Google APIs 16KB ARM64仮想端末でAndroid Instrumentationの全画面撮影。初回案内の表示がある撮影からアプリを入れ直した再試験を含む。SDKの広告リンクやインストールは操作していない。以下は画面配置の機種見本ではなく機能確認用。

| 操作 | iOS | Android |
| --- | --- | --- |
| 開始時の引き継ぎ | [初回](ios-start.png) | [初回](android-start.png) |
| 読み込み後 | [バナー](ios-banner.png) | [バナー](android-banner.png) |
| 設定→アプリ情報→広告の診断 | [非表示](ios-diagnostics.png) | [非表示](android-diagnostics.png) |
| 診断だけ閉じる | [非表示を維持](ios-about.png) | [非表示を維持](android-about.png) |
| 最後の画面を閉じる | [復帰](ios-return.png) | [復帰](android-return.png) |
| 50点で本文なしの保存 | [全画面](ios-full.png) | [全画面](android-full.png) |
| キャラクター解放 | [確認](ios-confirm.png)・[動画](ios-reward.png) | [確認](android-confirm.png)・[動画](android-reward.png) |
| 獲得と復帰 | [獲得](ios-earned.png)・[カイト](ios-unlocked.png) | [獲得](android-earned.png)・[ハル](android-after.png) |

Flutter静的解析は問題なし。全393件合格。実行後は検証用アプリを削除し、既存Simulatorを元の停止状態に戻した。専用Android仮想端末と専用adbは終了し、仮想端末を削除した。

## 内部配布

対象ソースは両OSとも4d4ef0ac58757495b14c9bb444e95815c475f9a9。正式成果物、検査結果、送信証跡、シンボルは ~/Library/Developer/OshaberiNikkiQA/testflight-20261220-b22-01a280cf 配下に保全。テスト用展開物と一時JDKを整理した。ストア審査提出・一般公開・掲載下書きの公開・AdMob申請なし。テスターの追加なし。

### Android 1.0.3（10）

Playの既存9、7、6を確認。内部9に続く10を新規作成。12月20日19:56 JSTに[内部テスト](https://play.google.com/console/u/0/developers/7310694952679241908/app/4972770978124912186/tracks/4701642061981124939?tab=releases)で「最新リリース 10 (1.0.3)」「内部テスターに公開」、バージョンコード1件を確認。選択済みは既存のテストリスト1名のみ。製品版7の操作なし。

開発用プラグインの登録をRelease用に再生成し、既存JDK17でLintがList.removeLast未対応だったため、配布元SHA-256を照合した一時Temurin 21.0.13.1でLintを再実行。検査の除外なし。bundletool検証、manifest、署名、既存アップロード証明書、3 ABIの本番広告3枠・診断・バックアップ・本作購読クライアント、画像260枚を検査。本人用Playライセンステスト構成を使用。テストカード以外の場合は購入を中止する。AAB SHA-256 は 038e9ca3d02889f2147b1efddaecc9e1158a772ca1b71e77bcc3744753adf02c。

### iOS 1.0.3（22）

21の受付とTestFlightを事前照合し、19:52の新規Archiveから既存のCloud Managed Apple Distributionで署名。App Store Connect通常配布、自動採番と内部限定はオフ。実機合格後に同一ビルドを審査候補にできる。Appleが12月20日19:55:34 JSTに1回受付。エラー0件。再送禁止。SDK 26.5に対する2027年4月以降の27要件と、GoogleMobileAds・UserMessagingPlatformのdSYM不足の警告あり。

Release設定、Archive、書き出しIPA、実送信IPAで販売有効、強制Sandboxなし、手動加入スイッチなし。TestFlightはApple側の環境で判定。本作の広告3枠、診断、ATT、購読履歴、バックアップ、本人確認の説明、アイコン、画像260枚、セリフ5,252件を検査。両IPAの署名証明書、実行ファイルUUID、AOTコード領域が一致。4組のシンボルを保全。通常生成設定に復元した。

書き出しIPA SHA-256 は 8995c3783c4e3bc3fd88472b5ffc169683732595b3dc43e2a73f9ff60b7ddce0。実送信IPAは 0346a7745ce12f219d2bd46fd1892eaa6ae333f73d1308fedc89aa14f5f88ac9。

[ビルド22](https://appstoreconnect.apple.com/teams/d4692217-58f1-459f-ba8d-d3f376974167/apps/6785041220/testflight/ios/e32d5d79-c8e9-4b2f-8507-3f150f191d88) の処理完了後、AES-GCM、PBKDF2とFlutterのTLS暗号スイートを照合し、本人指定の標準暗号・フランス配信なしで回答。「提出準備完了」を確認。日本語のテスト内容に、旧版へ戻さないこと、広告の診断と重なり・再表示、広告3形式、保存・移行・復元と購読の注意を登録し、再読込して全文一致を確認した。割当はTeam (Expo)の内部1名のみ、個人テスター0。内部グループで22が「テスト中」、残り90日。実機のインストールや本番枠の表示、購入結果は両OSとも未確認。
