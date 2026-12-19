# 2026年12月18日 ローカル試用版

`oshaberi-input-modal-preview-20261217` に本人が続けて承認した画面・文言・試験権利を合わせる。製品の唯一writerは作業①。基準HEADは `89e049ad94ff403fd8f3d6f85330a8f97e681c92`、正式feature branchは `feature/flutter-migration-20261217`。現物の最終検証結果・画像出所・ビルドhashは [QA記録](qa/input-modal-20261217/execution.json) を正とする。

## 入力とホーム

[入力popup](INPUT_MODAL.md) の手入力・音声入力、未確定bufferの分離、やり直す、OKによる一度だけ保存、権限拒否・背景化・中断保存、keyboard中のnative広告view撤去を採用する。入力popupの本文欄だけscrollを許容する。ホームは「書きかけN件・続きを書く」と専用draft選択を撤去し、大きな既存の日記アクションだけを使う。日付別draft原本・通常編集開始時の復元・他日データは保護する。

## 保存済み日記とカレンダー

保存直後と後日の閲覧は、共通のDiarySceneFrame／DiaryResultPanelでキャラ・コメント130・中央点数・本文frame・nav・広告予約枠を固定する。旧DiaryDetail routeは撤去した。閲覧はentryのcharacterId／score／content／保存commentを使い、現在の選択キャラやランダム新reactionへ置き換えない。ID／date／日時／未知fieldは読み取りだけで変えない。長文・旧commentは固定frameの前後ページで全文へ到達できる。現行speechの短文化を過去の保存commentへ適用しない。

ホームの「書いた日記を見る」は完全な閲覧専用。管理callbackもnullにして編集・削除へ到達させない。カレンダーの記入済み日だけ同じrendererに鉛筆／ゴミ箱を付ける。各hit領域48、tooltip付き、点数の中心を変えず本文領域を保つ。sourceを明示し、同一entryを開き直しても権限が漏れない。削除は従来の確認・expectedUpdatedAt照合を維持する。実ユーザー日記の削除検証は行わない。編集は元ID／createdAt／本文／未知fieldと競合保護を維持する。

閲覧にはsave・3秒自動帰還・保存後interstitialの所有者を作らない。下部Homeは実ホームへ即時帰還する。未記入日は選択日を保った従来のscore→choice→popup→自動保存、未来日は選択不可。カレンダーは月表示だけとし、「この月の日記一覧」とtoggle／list stateを削除する。各セルに日付行とscore行を常に同じ高さで予約し、空欄でも日付が上下しない。scoreは0も含め `n点`。狭幅のscoreは同じ予約枠内で収め、全文を保つ。非scrollの週ページ送りは月内全日付への到達用に維持する。

## 全キャラの文言と短い説明

追加承認 `oshaberi-dialogue-variation-20261218` により、下で説明する整えた740候補を先頭に保持したまま、各12カテゴリ3→8、方式選択1→5、各人101・全2020候補へ増量した。新規1280候補も同じ意味改行・口調・各行14文字以内を守る。挨拶では昨日の思い出／挑戦／気分、反応では喜び／日常／疲れ、本文では心に残った場面／感情／会話等の切り口を増やす。単に同じ文の語尾だけを変えない。正式sourceの全2020と元740保持を検査し、export時の固定数も新しい承認へ更新する。ランダム選択の方式は変えず、build／timerで再抽選しない。

active20体の全13種類・37候補ずつ、計740候補を維持する。話す言葉は最大2行、各行18書記素以内、`、。`なし。意味のまとまりに明示LFを置き、`？`／`！`は必要な口調として保持する。長い文は意味・問いの対象日・共感と励まし・話し方を保って短く改稿し、先頭だけ切り捨てたり18文字で分断しない。今回の完成文は各行14文字以内まで短くし、標準幅と小型320・文字1.3で実フォントの全候補をTextPainterで検証する。名前は独立した小ヘッダー、本文は従来の固定130内とし、ellipsis／clipで隠さない。任意の画面／倍率への保証ではない。

カイトの方式選択は正確に `日記の中身も書いていく？`＋LF＋`ゆっくりでいいよ`。ミリアの敬語、レオンの僕、カイトの俺、ひまりの先輩、長老の方言、殿／ござる、動物の鳴き声、関西弁、ルルの観測、さくらの語尾等を維持する。legacy hanaは対象外で原本保持。

短いdescriptionは別規則で、全20体を1行・12書記素以内・句読点／疑問符／感嘆符なしにする。レオンは `元気いっぱいで前向き`、ミリアは `優しくて温かい`。末尾の冗長な「キャラクター」は使わない。名前／button／本人の本文／保存commentにはこの制限を掛けない。スクロール可能な1列の選択カードで、狭幅・文字拡大でも自然な文字サイズと全文を維持する。

再生成の正本は `tool/flutter_speech.json` と `tool/flutter_character_metadata.json`。exportは旧Expo TSから変わらないmetadata／legacyを取り、Flutter用のactive文言・description／fallbackだけを検査して上書きする。20ID・カテゴリ・候補数・書記素・句読点を全件確認してから出力を開く。`node tool/export_characters.mjs --check` で非書込みのbyte再現性と素材一致を確認する。ExpoのTS、元画像、移行元rawは変更しない。

## ミリアとキャラ選択

キャラ選択だけは一覧の自然な縦scrollを許容する。全20体、説明、選択・解放へ到達でき、nav／bannerは固定。Home／score／choice／result／閲覧／calendar／設定／planは通常の非scrollと必要なページ送りを維持する。

共通CharacterPortraitの素材解決で、ミリアは全画面で採用済み透明5PNGへ統一。旧happy→joy、worry→concern、normal→normal、anger／contentも正式keyとして保持する。点数の3bandはjoy／normal／concernのままで、新しい怒り判定等は作らない。contain、原画のRGBA／1086×1448／描画範囲を保つ。Flutterの旧ミリア3PNGだけを参照置換後に削除し、再生成でも復活させない。旧Expoの原画／prototype／Archive／保護中v1六差分は保持する。

本人承認の他19体×5＝95PNGが②③の専用stagingで完成し、原本byte・SHA・1086×1448 RGBA・透明alphaを全件照合して正式に取り込んだ。Flutterは採用済みミリア5枚と合わせて**20体×5表情＝100PNG**。新95枚182,222,475 bytes、全100枚191,804,093 bytes（約182.9 MiB）。全体portraitの生成編集であり、顔以外のpixel完全一致やアニメーション用の厳密registrationは保証しない。原本を加工・再エンコードせずcontainで表示する。

新19体の正式入力は `flutter_app/assets/characters/portraits/`、採用一覧とhashは `tool/flutter_portraits.json`。共通resolverで全20体にnormal／joy／anger／concern／contentと旧happy／worryのaliasを適用する。Flutter旧3枚×20は撤去し、exportはExpoの旧3枚を再コピーしない。旧Expo／prototype／生成原本／制作staging／v1六差分は保持する。制作時の実promptと参照・採否記録、100枚の描画確認は [素材QA](qa/character-remake-20261218/integration.json) に保存する。

## 設定とプレミアムテスト

参照はDotの正式ローカル `PixelArtEditor-next`、HEAD `59b942db8cbc6c449b64e0ad2aca66f159d43410` の読み取り。金色workspace_premium（#D4AF37、見出し26）、横並びタイトルgap8／右空34、下線、特典icon24／枠28／gap12、設定leading32／icon24と項目名を参考にする。Dot固有の描画／backup／SKU／アカウントは持ち込まない。

価格案内は本人確定の **初回1か月無料・以後月額300円**。購入・復元の提供は準備中で、押しただけで成功／契約開始と扱わない。IAP接続、実購入、receipt偽装、TestFlight／採番／配布は行わない。確定特典は広告なし・全20キャラ、既存25premium配色もテストONで利用可。その他の新特典は作らない。

明示の開発／内部試用構成だけ、設定に「プレミアムテスト」Switchを表示する。Debugまたは明示の内部buildflagに限定し、通常Store Releaseには出さない。ON／OFFは既存の原子的なsettings保存が成功してから反映し、再起動で保持する。エラー時は元stateとUIを維持する。ONはテスト状態と明示し、実購入／無料trialとは別に扱う。

ON中はbanner／interstitial／rewardのrequest・attach・showを抑止し、既存広告予約領域は保持する。load前後・callback・show直前に有効権利とepochを再確認し、古いloadやpopup終了から広告が戻らないようにする。日次印は実表示時だけで、premiumによるskipで付けない。OFFは通常頻度へ戻る。

ON中の全キャラ選択を旧unlocked配列へ加算しない。OFFでは正規の永久／有期権利を再評価し、期限内の選択は継続、失効なら定義済みfallback、それ以外の試用だけの選択は安全な前選択へ戻す。前選択の有期権利も再評価する。themeはテスト前のfree／従来／未知rawを別に保持しOFFで復帰する。既存日記／draft／未知設定を変更しない。

設定はプラン／配色／入力方法の現仕様説明／使い方／FAQ／問い合わせ／Privacy／HP／規約／復元／広告privacy／不適切広告報告／アプリ情報／OSSをicon付きで用意する。内容や公開URLの未確定項目は「現在準備中です」と応答する。日記自身の `docs/privacy.html`／`docs/support.html` で確認したメールアドレスだけをmailtoへ接続し、本文の自動添付や送信はしない。メールアプリがなければ連絡先を表示する。DotのURLや推測した公開URLは使わない。アプリ情報は実build指定に対応する1.0.3 (14)。旧入力設定rawは保持し、画面は毎回方式を選ぶ現仕様を説明する。

## 新しい報酬解放は7日間

base4と旧 `unlockedCharacterIds` は従来の永久権利のまま。取得日時を捏造せず、一律に期限切れへ移行しない。`DiarySettings.unlocked`／storedへ有期・premiumのunionを混ぜない。これからSDKのearnedが確認できた報酬だけ、別の `rewardCharacterGrants {version:1, byId:{...}}` にgrantId／earned時のUTC grantedAt／解放日を含む7日間の終了（8日目の現地午前0時）のUTC expiresAtとcalendarV1（旧7×24時間の保存期限は維持）を原子的に保存する。表示や広告を閉じただけでは付与しない。

有効条件は `nowUtc < expiresAtUtc`。同時刻から無効。期限内の操作や重複callbackで延長しない。期限切れ後の新しいearnedはその時点から新7日。保存失敗の再試行は同じearned時刻／grantId／固定期限を使い、再度の広告を要求しない。rename後に応答だけ失敗したケースも同じ保存入口でdiskの既存grantを確認し、7日を積み上げない。操作待ち中に別選択が行われた場合は後発の選択を上書きしない。未知version／不正日時はraw保持して権利には使わない。

選択画面には「広告で7日間解放」、有効時は残り日数のみを表示する。確認popupは中央の「キャラ名を解放」＋下線、本文「広告を見て解放しますか？」、近接した7日説明、同幅のCancel／広告を見る（gap16、hit56）。Cancelは広告request／選択変更／grantなし。premium中はpopupも報酬広告も不要で、期限延長を書き込まない。

fallbackは正本metadataと `characterFallbacks` に明示し整合を検証する。genjii／aoi／jiiyamaru／takeru／kaito／haruはleon、tsubaki／yui／emi／serina／sakuraはmiria。動物等は委任に基づき、穏やかに寄り添うnyaoをmiria、pochi／pandamaru／pontarou／luluは中性的な既定leonとする。base4と旧永久権利は失効しない。

起動・復帰・選択とcommit時に同じresolverで判定し、前景中は次の失効時刻への単発Timerだけを使う。背景／disposeで取消し、OS常駐は作らない。失効した選択だけを最新state内で再照合してfallbackを保存する。動作中のEditor key／voice owner／controller／候補ID／本文／pendingInputは保持し、ホーム・次の新規開始へfallbackを反映する。過去entryと既存draftのcharacterIdを書き換えない。時刻は注入テストで検証しOS時計を変更しない。サーバー課金やオンライン時計改ざん対策は今回追加しない。

## 試用と整理

[INPUT_MODAL](INPUT_MODAL.md) の既存iPhone 17／iOS 26.5に更新導入する。開発サーバー／terminal／Codexがなくてもアプリアイコンで起動できることを現物で確認し、そのアプリとdevice／データを本人の継続利用のため保持する。実マイク録音はagentが開始しない。音声途中2枚はwidget mock、手入力・閲覧・設定等は出所をmetadataで明示する。実音声／Android実行／公開配布版の保証とは呼ばない。

Simulatorを通常終了して非稼働を確認し、再起動後に既存iPhone 17のアプリアイコンからホーム表示を確認した。別deviceが先に開いた場合はSimulatorの File → Open Simulator → iPhone 17 を選ぶ。新規deviceは作らず、既存アプリを消さない。アプリアイコンはiPhone内の検索で「おしゃべり日記」からも開ける。

通常Apple管理cache／サービスlogの当回局所例外は前の採用仕様を継承し、global guard／policy／hook／外国processを変更しない。正式repo・SDK/pub・build・対象device・QAはguardを維持する。新しいProject／worktree／Simulator／SDK／serverは作らない。所有プロセスと不要な一時画像／TMP／leaseを終了し、通常cacheと正式証跡・元データを保護する。

## 画面の確認用画像

最終100素材統合版の [キャラ選択](qa/character-remake-20261218/character-picker-final-native.png)／[ホーム](qa/character-remake-20261218/home-final-native.png)。全100枚の明暗確認シートは [素材画像一覧](qa/character-remake-20261218/screenshots.json)。最終回帰157件と静的解析は合格、同じ100素材入りDebug appを既存iPhone 17へ更新し、SDK利用終了後にアイコンから起動した。

手入力は実際の日本語かなOSキーボード。音声途中2枚はwidget上へnativeイベントを模した入力で、実マイク録音ではない。他の画面は既存Simulatorの実アプリ。詳細な出所・hashは [画像一覧](qa/input-modal-20261217/screenshots.json)。素材統合前の画面も含み、ミリア以外の旧キャラ画像が写るものは当時のUI確認記録として保持する。

![実際の日本語手入力](qa/input-modal-20261217/manual-native.png)

[音声途中1（mock）](qa/input-modal-20261217/voice-partial-1.png)／[音声途中2（mock）](qa/input-modal-20261217/voice-partial-2.png)／[保存直後](qa/input-modal-20261217/result-native.png)／[Homeから閲覧](qa/input-modal-20261217/saved-home-native.png)／[Calendarから管理付き閲覧](qa/input-modal-20261217/saved-calendar-native.png)／[月表示](qa/input-modal-20261217/calendar-native.png)／[キャラ選択](qa/input-modal-20261217/character-picker-native.png)／[設定OFF](qa/input-modal-20261217/settings-off-native.png)／[設定ON](qa/input-modal-20261217/settings-on-native.png)／[プラン](qa/input-modal-20261217/premium-native.png)／[解放確認](qa/input-modal-20261217/unlock-dialog-native.png)／[再起動後Home](qa/input-modal-20261217/home-ready-native.png)
