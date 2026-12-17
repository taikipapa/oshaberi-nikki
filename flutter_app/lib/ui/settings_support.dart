import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

const diarySupportEmail = 'taikipapa1019@yahoo.co.jp';
const diaryVersion =
    '${String.fromEnvironment('FLUTTER_BUILD_NAME', defaultValue: '1.0.3')} (${String.fromEnvironment('FLUTTER_BUILD_NUMBER', defaultValue: '14')})';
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
