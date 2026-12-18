# 利用規約と広告設定の検証記録

[利用規約全文](TERMS.md) はアプリ内の同一本文から抽出した。設定とプレミアムプランの両方から読める。運営者、保存、音声、広告について[本作の公式ポリシー](https://daitaina-games-website.daitaina-games-website.workers.dev/apps/oshaberi-nikki/privacy/)と現行実装を確認した。利用者の法令上の権利を制限する一律免責を置いていない。規約は実装用の文案であり、法務審査やストア承認は未実施。

## Flutter描画見本

394×854のiOS向け表示を合成データで描画した。下部の空きは広告予約領域。

- 規約 [1](terms-1.png) ／ [2](terms-2.png) ／ [3](terms-3.png) ／ [4](terms-4.png)
- [不適切な広告の報告先](contact.png) ／ [端末設定への確認](settings.png)

## 動作確認

[修正後の全テスト](../audit-fixes-20261219/tests.log)と[静的解析](../audit-fixes-20261219/analyze.log)が合格。通常と320×568・文字1.6倍で両入口から全ページを巡回し、連結した本文と全14項目の一致、前ページ、元画面、下部固定、保存不変を確認した。小画面のプラン料金表示で4pxのはみ出しがあり、文字サイズを保ち行間を調整した。広告報告の単独行を外し、設定の問い合わせから[専用窓口](https://taikipapa.github.io/oshaberi-nikki/support.html)のメールへ表示日時と内容を知らせる手順を表示した。アプリ情報・OSSライセンスを維持した。

端末設定への移動は両OSのFlutterテストでキャンセル、外側、戻る、移動連打、失敗を確認。OS呼出しは代替処理を使用し、ATT復帰時の再照合も既存テストで確認した。ドット絵工房はConsentForm.showPrivacyOptionsFormを使用するが、本作にUMPを追加していない。

- iOSは[標準のアプリ設定URL](https://developer.apple.com/documentation/uikit/uiapplication/opensettingsurlstring)を使用し、[トラッキング設定の手順](https://support.apple.com/ja-jp/102420)を併記。AppDelegateのSwift構文と実ハンドラを抜き出したSimulator SDK・Flutterでの型検査に合格。
- Androidは[AOSPの公開された広告設定アクティビティ](https://android.googlesource.com/platform/packages/modules/AdServices/+/refs/heads/main/adservices/apk/AndroidManifest.xml)を優先し、[プライバシー設定と一般設定](https://developer.android.com/reference/android/provider/Settings#ACTION_PRIVACY_SETTINGS)へ順次フォールバックする。公開されたシステムアプリだけを対象とする。[端末での広告設定](https://support.google.com/android/answer/13720755?hl=ja)は機種差がある。SDK 36・Flutter埋込みライブラリでKotlinソースをコンパイルし、Manifestの照会対象と両OS生成元の一致を確認した。
- [Apple審査ガイドライン2.5.18](https://developer.apple.com/app-store/review/guidelines/#software-requirements)を参照。実機設定画面での各機種の遷移、実広告操作、メール送信、全体ビルド、配布は行っていない。
