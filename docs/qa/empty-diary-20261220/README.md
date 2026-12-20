# 点数のみの日記を空欄で表示

ホーム・カレンダーからの閲覧と保存直後の結果で共有する DiaryResultPanel から代替文を外し、空文字もそのまま FixedTextPages に渡す。本文の枠、余白、高さの指定、点数とキャラクターの表示、入力画面、保存処理は変更していない。

Flutter の Widget テストでカレンダーから開く0点の日記と、本文をスキップした0〜100点の境界10例について、枠の高さがあり内部の表示文字列が空であることを確認した。本文ありの長文ページ送り、点数と表情、削除取消後のデータ保持も確認した。

- [関連52件すべて成功](tests.log) — flutter_app で flutter test --no-pub --concurrency=1 -r expanded を実行。対象は choice_result、saved_view、home_editor_layout、diary_prompts、final_navigation の各テスト。
- [静的解析で指摘なし](analyze.log) — flutter analyze --no-pub

実機での表示確認、採番、配布、ストア操作は行っていない。
