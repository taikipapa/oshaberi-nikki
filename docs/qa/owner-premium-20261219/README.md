# 本人用の加入テスト

[OFF](plan.png) → [購入確認](plan-confirm.png) → [歓迎](plan-welcome.png) → [ON](plan-active.png)。右上のスイッチからも開始・終了できる。確認を取り消すと無料のまま。テストの保存に失敗した場合は歓迎を出さない。ONの間は月別分析、全20人、追加25配色を利用でき、広告を抑止する。OFFでは元の無料権利と広告条件を再評価する。実ストアの購入、解約、復元は行わない。

[小画面のOFF](plan-small.png) ／ [購入確認](plan-confirm-small.png) ／ [ON](plan-active-small.png)。Flutterの合成表示で、標準394×854と文字1.6倍の320×568を使用した。

## Releaseの照合

送信済みビルド16のIPAを保存済みSHA-256と照合し、内部限定だが加入テストのスイッチがないことを再確認した。今回の変更を反映した配布は行っていない。

同じ版番号のまま、FlutterのiOS Release設定を専用ファイルあり・なしで照合した。各DART_DEFINESを使い flutter assemble の release_ios_bundle_flutter_assets でarm64のApp.frameworkをコンパイル。両方の実行コードで右上スイッチと購入確認ダイアログの識別子を検査した。[本人用](owner-aot.json) ／ [通常版](public-aot.json) ／ [旧IPA・指定漏れ・誤った組合せを拒否](rejected-configurations.json)。通常設定は検証前と同一に復元。新規Archive、署名配布、実機への導入、実購入は実施していない。

[専用指定の画面・広告・模擬購入テスト](owner-tests.log) ／ [通常の全テスト](tests.log) ／ [Sandbox指定の代替ストア試験](sandbox-fake.log) ／ [静的解析](analyze.log)。購入済みの代替ストアでスイッチの両方向と購入確認を試し、実際の加入状態に相当する値が変わらず、注文・復元・管理呼び出しは0件であることを確認。

Sandbox試験はフラグだけの構成では公開キーの照合で失敗したため、既存の本作用Sandbox定義を使って別途再実行し21件が合格。専用シミュレーションとは混在させていない。
