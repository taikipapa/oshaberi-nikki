# iOS 1.0.6（40）提出用の文章と画像

2026-12-27にApp Store Connectの1.0.6へ登録し 再読込後に文章5点の一致と画像10枚の順番を確認。公開中の1.0.5（34）からの変更として書いている。

- description.txt 概要、whatsNew.txt 新機能、promotionalText.txt プロモーション、keywords.txt キーワード（変更なし）、notes.txt 審査メモ。
- 文章で足した所: 言葉の登録、自動改行、「えーと」を省くこと、最初の文字が出てから時間を数えること。審査メモの「大きいマイクを押して始める」を「選ぶとすぐ始まる」に訂正。
- 画像は5枚目に「言葉の登録」を足し バックアップの1枚を外した（上限10枚）。ほかの9枚は ../ios-1.0.4-b31-ja/screenshots と同じ。
- 5枚目の画面は `STORE_QA=<出力先> flutter test test/store_preview.dart --plain-name words`（flutter_app）で描き このフォルダで `STORE_QA=<同じ出力先> python3 layout.py`。登録された言葉は架空。
