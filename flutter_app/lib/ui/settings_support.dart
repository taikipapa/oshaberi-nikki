import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

const diarySupportEmail = 'taikipapa1019@yahoo.co.jp';
const diaryVersion =
    '${String.fromEnvironment('FLUTTER_BUILD_NAME', defaultValue: '1.0.3')} (${String.fromEnvironment('FLUTTER_BUILD_NUMBER', defaultValue: '15')})';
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

Future<void> contactDiary(BuildContext context) async {
  try {
    if (await _links.invokeMethod<bool>('support') == true) return;
  } catch (_) {
    /* Simulator may have no Mail app. */
  }
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('問い合わせ'),
      content: const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('メールアプリを開けませんでした\nお問い合わせ先'),
          SizedBox(height: 12),
          SelectableText(diarySupportEmail),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('閉じる'),
        ),
      ],
    ),
  );
}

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
  homepage(
    'https://daitaina-games-website.daitaina-games-website.workers.dev/apps/oshaberi-nikki/',
  ),
  privacy(
    'https://daitaina-games-website.daitaina-games-website.workers.dev/apps/oshaberi-nikki/privacy/',
  );

  const DiarySite(this.url);
  final String url;
}

bool _siteRequestActive = false;

Future<void> confirmSite(BuildContext context, DiarySite site) async {
  if (_siteRequestActive) return;
  _siteRequestActive = true;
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
                  const Text('サイトに移動します。よろしいですか？', textAlign: TextAlign.center),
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
      if (await _links.invokeMethod<bool>('openWeb', site.url) == true) return;
    } on PlatformException {
      // A browser may be missing or unavailable on this device.
    } on MissingPluginException {
      // Use the same failure message on unsupported platforms.
    }
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        content: const Text('ブラウザを開けませんでした。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('閉じる'),
          ),
        ],
      ),
    );
  } finally {
    _siteRequestActive = false;
  }
}
