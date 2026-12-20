import '../services/banner_guard.dart';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class DiaryVersionLabel extends StatefulWidget {
  const DiaryVersionLabel({super.key});
  @override
  State<DiaryVersionLabel> createState() => _DiaryVersionLabelState();
}

class _DiaryVersionLabelState extends State<DiaryVersionLabel> {
  late final _version = _links.invokeMethod<String>('appVersion');
  @override
  Widget build(BuildContext context) => FutureBuilder<String?>(
    future: _version,
    builder: (_, snapshot) => Text(
      snapshot.hasData
          ? 'バージョン ${snapshot.data}'
          : snapshot.connectionState == ConnectionState.done
          ? 'バージョンを取得できませんでした'
          : 'バージョンを確認しています',
    ),
  );
}

const _links = MethodChannel('com.daitaina.oshaberi/links');

Future<void> preparedFeature(BuildContext context, String title) =>
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: const Text('現在準備中です'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('閉じる'),
          ),
        ],
      ),
    );

class SettingsLeadingIcon extends StatelessWidget {
  const SettingsLeadingIcon(this.child, {super.key});
  final Widget child;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 32,
    height: 24,
    child: Center(
      child: ExcludeSemantics(
        child: IconTheme.merge(
          data: const IconThemeData(size: 24),
          child: child,
        ),
      ),
    ),
  );
}

// Keep these exact destinations in sync with both native openWeb handlers.
enum DiarySite {
  contact('https://taikipapa.github.io/oshaberi-nikki/support.html'),
  homepage(
    'https://daitaina-games-website.daitaina-games-website.workers.dev/apps/oshaberi-nikki/',
  ),
  privacy(
    'https://daitaina-games-website.daitaina-games-website.workers.dev/apps/oshaberi-nikki/privacy/',
  );

  const DiarySite(this.url);
  final String url;
}

bool _leavingApp = false;

Future<void> confirmSite(BuildContext context, DiarySite site) => _confirmExit(
  context,
  message: 'サイトに移動します。よろしいですか？',
  hint: site == DiarySite.contact
      ? '広告の報告は、移動先のメール宛てに表示日時と広告の内容をお送りください。'
      : null,
  launch: () => _links.invokeMethod<bool>('openWeb', site.url),
  failure: 'ブラウザを開けませんでした。',
);

Future<void> confirmAdSettings(BuildContext context) {
  final ios = Theme.of(context).platform == TargetPlatform.iOS;
  final hint = ios
      ? 'トラッキングの項目がない場合は、設定の「プライバシーとセキュリティ」→「トラッキング」をご確認ください。'
      : '広告の項目がない場合は、端末の設定で「広告」を検索してください。機種により表示が異なります。';
  return _confirmExit(
    context,
    message: ios ? '端末の設定に移動します。\nよろしいですか？' : '端末の設定に移動します。よろしいですか？',
    hint: ios ? null : hint,
    guidance: ios ? const _TrackingGuide() : null,
    launch: () => _links.invokeMethod<bool>('openAdSettings'),
    failure: '端末の設定を開けませんでした。\n$hint',
  );
}

class _TrackingGuide extends StatelessWidget {
  const _TrackingGuide();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final itemStyle = theme.textTheme.titleMedium?.copyWith(
      fontWeight: FontWeight.w600,
    );
    Widget centered(String text, TextStyle? style) => FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(text, textAlign: TextAlign.center, style: style),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        centered('トラッキングの項目がない場合は\n以下の順にご確認ください。', theme.textTheme.bodyMedium),
        const SizedBox(height: 16),
        centered('プライバシーとセキュリティ', itemStyle),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Icon(
            Icons.arrow_downward,
            color: theme.colorScheme.primary,
            size: 24,
          ),
        ),
        centered('トラッキング', itemStyle),
      ],
    );
  }
}

Future<void> _confirmExit(
  BuildContext context, {
  required String message,
  String? hint,
  Widget? guidance,
  required Future<bool?> Function() launch,
  required String failure,
}) async {
  if (_leavingApp) return;
  _leavingApp = true;
  try {
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialog) {
        Widget action(String label, bool open) => Expanded(
          child: TextButton(
            style: TextButton.styleFrom(
              minimumSize: const Size(0, 48),
              padding: const EdgeInsets.symmetric(horizontal: 2),
              side: BorderSide.none,
            ),
            onPressed: () {
              if (ModalRoute.of(dialog)?.isCurrent == true) {
                Navigator.pop(dialog, open);
              }
            },
            child: Text(label, textAlign: TextAlign.center),
          ),
        );
        return Dialog(
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 24,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (guidance == null)
                    Text(message, textAlign: TextAlign.center)
                  else
                    Flexible(
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                message,
                                textAlign: TextAlign.center,
                                style: Theme.of(dialog).textTheme.titleMedium,
                              ),
                            ),
                            const SizedBox(height: 24),
                            guidance,
                          ],
                        ),
                      ),
                    ),
                  if (hint != null) ...[
                    const SizedBox(height: 12),
                    Text(hint, style: Theme.of(dialog).textTheme.bodySmall),
                  ],
                  const SizedBox(height: 16),
                  Row(children: [action('キャンセル', false), action('移動', true)]),
                ],
              ),
            ),
          ),
        );
      },
    );
    if (approved != true || !context.mounted) return;
    try {
      if (await BannerScope.system(context, launch) == true) return;
    } on PlatformException {
      // The OS may have no handler for this destination.
    } on MissingPluginException {
      // Use the same failure message on unsupported platforms.
    }
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        content: Text(failure),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('閉じる'),
          ),
        ],
      ),
    );
  } finally {
    _leavingApp = false;
  }
}
