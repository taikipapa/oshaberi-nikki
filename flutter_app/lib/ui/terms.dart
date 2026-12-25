import 'fit_text.dart';
import 'settings_divider.dart';

import 'package:material_ui/material_ui.dart';

import 'fixed_pages.dart';

Future<void> openTerms(BuildContext context) =>
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const TermsPage()));

const diaryTerms = [
  ('ご利用にあたって', 'この規約は西山高弘が提供する\n「おしゃべり日記」に適用されます\nご利用の前にお読みください'),
  (
    '日記の権利と保存',
    '書いた日記の著作権はあなたにあります\n他の方の文章や個人情報を扱うときは\nその方の権利を尊重してください\n\n日記と設定はこの端末に保存されます\nアプリを削除するとデータも消えます\n端末の故障や機種変更で失うこともあります',
  ),
  (
    'バックアップ',
    '【保存】\n日記と一部の設定を保存できます\n購入や広告で得た利用権は含まれません\n\n【パスワード】\n初期設定ではファイルを暗号化します\n保護をオフにするとファイルを持つ人が\n内容を読めるようになります\n\nパスワードはこの端末のアプリ内だけに保存します\n機種変更や再インストールの前に\nパスワードを控えてください\n\n保護ありのファイルを復元するときだけ\n保存したときのパスワードが必要です\n変更前のファイルには以前のパスワードを使います',
  ),
  (
    '音声入力と個人情報',
    '音声入力にはマイクと端末の音声認識を使います\n音声はOSや認識サービスの設定に従って処理されます\nアプリが独自に音声を録音・保存・送信することはありません\n手入力も選べます\n\n日記の本文は運営者に送信しません\n詳しくは設定の「プライバシーポリシー」をご覧ください',
  ),
  (
    '広告とキャラクターの解放',
    '広告の配信にGoogle AdMobを使います\n識別子やIPアドレスなどが収集される場合があります\n\nキャラクターを解放する広告を見るかどうかは選べます\n端末の現地日付で報酬を受け取った日を1日目とし\n8日目の午前0時に利用期限が切れます\n\nすでに解放したキャラクターの期限は変わりません\n初めから使えるキャラクターと期限なしで解放したキャラクターに期限はありません',
  ),
  (
    'プレミアムプラン',
    '月額料金はストアに表示される金額です\n次の特典を利用できます\n\n・広告の非表示\n・音声入力を最大5分に延長\n・音声入力で使う言葉の登録\n・オフラインでの利用\n・すべてのキャラクターの利用\n・追加のカラーテーマの利用\n・端末内の点数を集計する月別分析\n\n無料プランはインターネット接続が必要です\nプレミアムは無料体験中もオフラインで使えます\n最後のオンライン加入確認から最大72時間で\n購読期限内に限ります\n\n無料体験はストアが対象と判定した場合に限ります\n期間と料金は購入前にストアの確認画面でご確認ください',
  ),
  (
    '自動更新・解約・購入の復元',
    '無料体験がある場合は体験の終了後から\nない場合は購入時から月額料金がかかります\n解約するまで毎月自動で更新されます\n\n更新しない場合は期間終了の24時間以上前に\n購入したストアで解約してください\nアプリを削除しても解約されません\n利用期限が過ぎると無料プランに戻ります\n\n購入時と同じストアのアカウントで\n「購入を復元」を選んでください\n日記はこの操作では復元されません\n\n購入の確認にはRevenueCatを使い\n匿名の利用者IDや購入情報を処理します\n通信できないと特典を確認できないことがあります',
  ),
  (
    '禁止事項と著作権',
    '次の行為は禁止です\n\n・広告を不正に操作すること\n・報酬を不正に取得すること\n・運営を妨げること\n・他の方の権利を侵害すること\n\nキャラクターや画像などの権利は運営者または各権利者にあります\n法令やライセンスで認められた範囲を超える無断転載はできません',
  ),
  (
    'サービスの変更・責任・規約変更',
    '保守や障害のため一時的にサービスを停止することがあります\n重要な機能の変更やサービスの終了は\n緊急の場合を除き公式サイトなどで事前にお知らせします\n\n端末や通信の状態によっては音声認識や広告が使えない場合があります\n運営者は消費者契約法などの法令に基づく責任を負います\n\n法令に従って規約を変更するときは\n変更内容と適用日を公式サイトなどで事前にお知らせします\n同意が必要な場合は適用前に同意を求めます',
  ),
  (
    'お問い合わせ',
    '設定の「問い合わせ」から窓口を開けます\n\n不適切な広告については表示日時と広告の内容を窓口のメール宛てにお知らせください\n日記の本文は不要です',
  ),
];

const _icons = [
  Icons.info_outline,
  Icons.menu_book_outlined,
  Icons.backup_outlined,
  Icons.mic_none,
  Icons.people_outline,
  Icons.workspace_premium_outlined,
  Icons.autorenew,
  Icons.copyright,
  Icons.gavel_outlined,
  Icons.mail_outline,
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
    appBar: AppBar(bottom: const SettingsDivider(), title: const Text('利用規約')),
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
            double height(String text, TextStyle style, [double inset = 0]) {
              painter.text = TextSpan(text: text, style: style);
              painter.layout(maxWidth: size.maxWidth - inset);
              return painter.height;
            }

            final pages = <List<Widget>>[[]];
            var used = 0.0;
            for (final (i, section) in diaryTerms.indexed) {
              final (title, content) = section;
              final label = '${i + 1}　$title';
              final header =
                  height(label, heading, 30).clamp(22.0, double.infinity) + 13;
              final parts = header + height(content, body) <= available
                  ? [content]
                  : _splitTerms(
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
                  Semantics(
                    header: true,
                    child: Row(
                      children: [
                        Icon(_icons[i], size: 22),
                        const SizedBox(width: 8),
                        Expanded(child: FitText(label, style: heading)),
                      ],
                    ),
                  ),
                  const Divider(height: 13),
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

// Keep each paragraph together when possible, including the password subheading.
List<String> _splitTerms(
  String source,
  TextStyle style,
  double width,
  double height,
  TextScaler scaler,
  TextDirection direction,
  Locale locale,
) {
  final result = <String>[];
  var rest = source;
  while (rest.isNotEmpty) {
    final fit = textPages(
      rest,
      style,
      width,
      height,
      scaler,
      direction,
      locale,
    ).first;
    var end = fit.length;
    if (end < rest.length) {
      final paragraph = fit.lastIndexOf('\n\n');
      final line = fit.lastIndexOf('\n');
      if (paragraph > fit.length ~/ 3) {
        end = paragraph + 2;
      } else if (line > 0) {
        end = line + 1;
      }
      for (final label in ['【保存】', '【パスワード】']) {
        final index = rest.indexOf(label);
        if (index > 0 && index < end && end <= index + label.length + 1) {
          end = index;
        }
      }
    }
    result.add(rest.substring(0, end));
    rest = rest.substring(end);
  }
  return result;
}
