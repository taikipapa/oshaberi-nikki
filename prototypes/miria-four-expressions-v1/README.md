# ミリア・喜怒哀楽の透過静止画

承認済みの[透過通常画像](../miria-normal-transparent-v1/miria-normal-transparent.png)を基準に、内蔵image_genの参照編集で各1回、4枚を作成しました。すべて1086×1448のRGBA PNG、合計7,638,176 bytesです。

| 表情 | 画像 | 描き分け | bytes |
|---|---|---|---:|
| 喜 | [miria-joy.png](miria-joy.png) | 目を開いた明るい笑顔 | 1,928,036 |
| 怒 | [miria-anger.png](miria-anger.png) | 眉を軽く寄せた共感の不満 | 1,899,775 |
| 哀 | [miria-concern.png](miria-concern.png) | 心配して寄り添う表情 | 1,905,963 |
| 楽 | [miria-content.png](miria-content.png) | 目を細めた穏やかな楽しさ | 1,904,402 |

[実際の生成指示4本と参照/生成原本](prompts.json)、[個別SHA・透過・確認記録](record.json)。白/暗背景で通常画像と並べ、4表情の区別、顔立ち・髪・衣装・姿勢・画角、白服/白目/肌/主要な細髪を目視確認しました。生成編集であり、顔以外の画素完全一致やアニメーション用の厳密な位置合わせを保証するものではありません。出力PNGは再加工せず保存しました。

元の通常画像、背景付き原画、過去試作と停止中v1差分は保持。製品素材の置換、アニメーション、SDK/build、採番、Archive/TestFlight/Store配布は行っていません。新環境・サーバーは作成せず、確認用の一時比較画像は整理しました。
