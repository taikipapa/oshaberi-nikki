# キャラクター画像のWebP移行

原画は artwork/portraits に保管する。manifest.json は移行前の承認記録をそのまま使い、path のファイル名部分が同じディレクトリにある原画を指す。実行時の参照先と生成物のハッシュは tool/flutter_portraits.json に分けて記録する。ミリアの通常表情は比較時と同じ204,206バイト。

## 追加と再生成

1. 新しい原画は ID_表情.png で保管し、原画の manifest.json に既存と同じ5表情、path、SHA-256、バイト数、制作担当を追加する。path は assets/characters/portraits/ 以下、ミリアだけ miria-approved/ 以下の従来の論理名。原画を Flutter の assets に置かない。
2. リポジトリ直下で `python3 tool/encode_portraits.py --quality 80` を実行する。比較時のPillow同梱ライブラリ libpng16.16.dylib と libwebp.7.dylib を使い、別の場所にある場合は --lib-dir を指定する。png_image のRGBAを WebPEncodeRGBA に渡し、復号後の寸法・全画素のアルファ値を照合する。RGBは非可逆圧縮。品質変更時は引数と生成スクリプトの既定値、export_characters.mjs の採用値を合わせる。WebPから再圧縮しない。
3. `python3 tool/encode_portraits.py --check` で書き換えずに原画から再生成してバイト比較する。キャラ追加時は定義・セリフ・件数も更新し、`node tool/export_characters.mjs` の後に `node tool/export_characters.mjs --check` を実行する。
4. flutter_app で `flutter build bundle --no-pub --asset-dir=build/portrait-bundle-20261219` を空の出力先に実行し、`python3 ../tool/verify_portrait_bundle.py build/portrait-bundle-20261219` で物理ファイル一覧、形式、容量、ハッシュを照合する。文字通りのディレクトリ名は変更可。

[再生成](regenerate.log) ／ [Flutterバンドル](bundle.log) ／ [静的解析](analyze.log) ／ [Flutterテスト](tests.log)

バンドルはFlutterのデバッグ用出力。ストア配布サイズ、署名済みIPAやAABの容量は未測定。

## 今回の結果

原画260枚は移行前のGitオブジェクトと全件一致。506,321,886バイトから44,754,310バイトへ、461,567,576バイト（91.16%）削減。実バンドルのキャラクター画像はWebP 260枚、PNG 0枚。全体は144,821,861バイト。
