import 'package:material_ui/material_ui.dart';

import 'fixed_pages.dart';

Future<void> openTerms(BuildContext context) =>
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const TermsPage()));

const diaryTerms = [
  ('ご利用にあたって', 'この規約は、西山高弘が提供する「おしゃべり日記」の利用に適用されます。利用前に内容をご確認ください。'),
  ('日記の権利', 'ご自身が書いた日記の著作権はご本人に帰属します。他の方の文章や個人情報を扱うときは、その方の権利を尊重してください。'),
  (
    '保存とデータの消失',
    '日記と設定はこの端末に保存されます。アプリを削除すると消え、端末の故障や機種変更で失うこともあります。日記・下書き・対象設定のバックアップは初期設定で暗号化します。保護をオフにするとファイルを持つ人が内容を読めます。パスワードはこの端末のこのアプリだけに保存します。機種変更・再インストール後や変更前の暗号化ファイルには保存時のパスワードが必要です。購入や広告の利用権は含みません。',
  ),
  (
    '音声入力',
    'マイクと端末の音声認識を使います。音声の処理はOSや認識サービスの設定に従います。本アプリは音声を独自に録音・保存・送信しません。手入力も選べます。',
  ),
  (
    '個人情報と広告',
    '日記本文を運営者に送信しません。広告配信にGoogle AdMobを使い、識別子やIPアドレスなどが収集される場合があります。詳細は設定の「プライバシーポリシー」をご確認ください。',
  ),
  (
    'キャラクターの解放',
    '解放用の広告を見るかは選べます。新たに解放したキャラクターは、報酬を受け取った日の端末の現地日付を1日目とし、8日目の午前0時に利用期限が切れます。すでに解放済みのキャラクターの期限は変わりません。初めから使えるキャラクターと従来の無期限の解放には期限を設けません。',
  ),
  (
    'プレミアムプラン',
    '月額プランは広告非表示・全キャラクター・追加配色・月別分析を提供します。月別分析は端末内で記録した点数を集計します。日本での料金は月額300円です。無料体験はストアが対象と判定した場合のみ適用されます。期間と料金は購入前にストアの確認画面でご確認ください。',
  ),
  (
    '自動更新と解約',
    '無料体験がある場合は終了後、ない場合は購入時から月額料金が発生し、解約まで毎月自動更新されます。更新を希望しない場合は期間終了の24時間以上前に購入したストアで解約してください。アプリの削除では解約されません。利用期限後は無料プランに戻ります。',
  ),
  (
    '購入の復元と確認',
    '同じストアの購入アカウントで「購入を復元」を選んでください。日記は復元されません。購入確認にはRevenueCatを利用し、匿名の利用者IDや購入情報を処理します。通信できない場合は特典を確認できないことがあります。',
  ),
  (
    '禁止事項と知的財産',
    '不正な広告操作や報酬の取得、運営の妨害、第三者の権利侵害は禁止します。キャラクターや画像などの権利は運営者または各権利者にあります。法令やライセンスで認められた範囲を超える無断転載はできません。',
  ),
  (
    'サービスの変更・終了',
    '保守や障害のため提供を一時停止することがあります。重要な機能の変更や提供終了は、緊急の場合を除き、事前に公式サイトなどでお知らせします。',
  ),
  ('責任について', '端末や通信の状態によって、音声認識や広告を利用できない場合があります。運営者は、消費者契約法などの法令に基づく責任を負います。'),
  (
    '規約の変更',
    '法令に従って規約を変更する場合は、変更内容と適用日を公式サイトなどで事前にお知らせします。同意が必要な場合は、適用前に同意を求めます。',
  ),
  (
    'お問い合わせ',
    '設定の「問い合わせ」から窓口を開けます。不適切な広告は、表示日時と広告の内容を窓口のメール宛てにお知らせください。日記本文は不要です。',
  ),
];

class TermsPage extends StatefulWidget {
  const TermsPage({super.key});
  @override
  State<TermsPage> createState() => _TermsPageState();
}

class _TermsPageState extends State<TermsPage> {
  int _page = 0;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('利用規約')),
    body: SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        child: LayoutBuilder(
          builder: (context, size) {
            final scaler = MediaQuery.textScalerOf(context);
            final direction = Directionality.of(context);
            final locale = Localizations.localeOf(context);
            final body = DefaultTextStyle.of(context).style
                .copyWith(fontSize: 15, height: 1.45);
            final heading = body.copyWith(
              fontSize: 17,
              fontWeight: FontWeight.bold,
            );
            final available = size.maxHeight - 48;
            final painter = TextPainter(
              textDirection: direction,
              textScaler: scaler,
              locale: locale,
            );
            double height(String text, TextStyle style) {
              painter.text = TextSpan(text: text, style: style);
              painter.layout(maxWidth: size.maxWidth);
              return painter.height;
            }

            final pages = <List<Widget>>[[]];
            var used = 0.0;
            for (final (i, section) in diaryTerms.indexed) {
              final (title, content) = section;
              final label = '${i + 1}　$title';
              final header = height(label, heading) + 4;
              final parts = header + height(content, body) <= available
                  ? [content]
                  : textPages(
                      content,
                      body,
                      size.maxWidth,
                      available - header,
                      scaler,
                      direction,
                      locale,
                    );
              for (final part in parts) {
                final block = header + height(part, body);
                if (used > 0 && used + 16 + block > available) {
                  pages.add([]);
                  used = 0;
                }
                if (used > 0) {
                  pages.last.add(const SizedBox(height: 16));
                  used += 16;
                }
                pages.last.addAll([
                  Semantics(header: true, child: Text(label, style: heading)),
                  const SizedBox(height: 4),
                  Text(part, key: ValueKey('terms-body-$i'), style: body),
                ]);
                used += block;
              }
            }
            painter.dispose();
            _page = _page.clamp(0, pages.length - 1);
            return Column(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: pages[_page],
                  ),
                ),
                PageButtons(
                  page: _page,
                  count: pages.length,
                  onPage: (p) => setState(() => _page = p),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}
