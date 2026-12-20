# おしゃべり日記のアイコンとストア掲載画像

2026-12-20 ／ oshaberi-icon-store-20261220

[一覧見本](../../../store/preview.png) ・ [掲載素材ZIP](../../../store/oshaberi-nikki-store.zip) ・ [iOS](../../../store/app-store/) ・ [Android](../../../store/google-play/)

## 採用アイコン

メインはミリアとレオン。ぱんだ丸は登場キャラの一人。採用①の余白なし原画（1254×1254、RGB）を [原寸で保管](../../../store/icons/miria-leon-source.png) した。旧Expoのファイルは維持した。FlutterのiOSはAppIcon 19指定・15ファイル、Androidは通常5密度とアダプティブアイコン。両方の顔が中央の表示範囲に収まるようAndroidの前景に各辺15%のインセットを設けた。ストア用は角丸や縁を付けず1024×1024と512×512を収録した。

## 撮影

製品ソース 381217c の DiaryApp、実際のFlutter画面・収録WebPを使用。現行のDartとアセットを既存のデバッグ用ネイティブホストの専用コピーに載せた。撮影時のデータと課金・広告の接続だけを差し替えた。2026年12月27日を例に1〜26日の架空の点数をメモリ内で用意し、実データを読まない。プレミアムの表示は既存テストの購読検証用データを使用。実購入、広告要求、実通知、ストア接続なし。日付はアプリ内の撮影用設定であり、OS時計の書き換えはない。

両OSとも01ミリアのホーム、02レオンの点数入力、03キャラクター一覧、04カレンダー、05日ごとの点数、06曜日ごとの平均点。月別分析と広告なし・全キャラクター利用はプレミアムの例。計12枚を目視確認した。OS全画面を直接保存し、全画素で255のアルファチャンネルだけを除いてRGBにした。切り抜き・画面合成・文字やステータスバーの差し替えなし。元画像の全RGB値と照合した。一覧見本だけは縮小して説明を添えた。

| 撮影先 | 実測サイズ | 倍率 | 安全領域（上・下・左・右） | 文字 |
|---|---|---|---|---|
| iPhone 17 Pro Max Simulator、iOS 26.5 (23F77) | 1320×2868 px、440×956 pt | 3 | 186・102・0・0 px（62・34・0・0 pt） | large、16→16 |
| Android Emulator、Pixel 8プロファイル、Android 16 API 36、16 KB | 撮影用の1080×1920 px、432×768 dp | 2.5、400 dpi | 132・60・0・0 px | 1.0、16→16 |

端末寸法はOS上でFlutterViewのphysicalSize、devicePixelRatio、viewPaddingを取得した。[実測ログ](measurements.txt)。iOSは既存の停止中の17 Pro Maxを起動し、別IDで導入、simctl io screenshot で取得。Androidは既存AVDがないため既存のSDKイメージから専用AVDを作り、adb exec-out screencap で取得した。Google Play用は9対16の表示を起動時から設定した。実機撮影ではない。

## 検証・整理

[アイコン・全画素照合](validation.txt) ・ [SHA-256](sha256.txt) ・ [解析](analyze.log) ・ [テスト](tests.log)

- Xcode actoolでiOSアイコンを含むカタログをコンパイル。Android SDK 36のaapt2でリソースをコンパイル・リンク。実機ホームのマスク別表示は未確認。
- flutter_app で flutter analyze --no-pub は指摘なし。portrait_assets、home_layout、monthly_analysis の計22件が成功。リポジトリ直下で python3 tool/check_store_art.py により寸法とZIP内の16ファイルの完全一致を確認した。
- 撮影担当は作業①（01a280cf-b0b2-7033-88bf-8d602bf8608d）。既存Simulatorから専用アプリだけを取り除き、元の停止状態に戻した。他のSimulatorや本人アプリは維持した。Android専用エミュレータと専用ADBを停止。専用AVD、ホスト、撮影の中間ファイルは .qa/store-01a280cf-20261220 に隔離し、検証と保全後に整理する。
- 採番、実機操作、配布版作成、ストアへの登録・送信は行っていない。
