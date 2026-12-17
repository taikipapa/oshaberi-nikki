import 'package:material_ui/material_ui.dart';

import '../data/diary_store.dart';
import '../domain/ui_theme.dart';
import 'theme.dart';
import 'fixed_pages.dart';
import 'theme_catalog.dart';

class PremiumMark extends StatelessWidget {
  const PremiumMark({super.key, this.size = 24});
  final double size;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Icon(
      Icons.workspace_premium,
      color: const Color(0xffd4af37),
      size: size,
    ),
  );
}

class PremiumPlanPage extends StatelessWidget {
  const PremiumPlanPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('プレミアムプラン')),
    body: const Padding(
      padding: EdgeInsets.all(24),
      child: Column(
        children: [
          PremiumMark(size: 48),
          SizedBox(height: 16),
          Expanded(
            child: FixedTextPages(
              text: '料金・購入の提供は準備中です。\n\nプレミアム向けの25種類の配色を、カラーテーマ画面でプレビューできます。\n\n購入の受付を開始する際に、料金と利用できる内容をご案内します。',
            ),
          ),
        ],
      ),
    ),
  );
}

class ThemeSwatch extends StatelessWidget {
  const ThemeSwatch({super.key, required this.kind});
  final UiThemeKind? kind;
  @override
  Widget build(BuildContext context) {
    final colours = kind == null
        ? [
            DiaryTheme.background,
            Colors.white,
            const Color(0xff9b5e00),
            DiaryTheme.accent,
          ]
        : themeSwatchColours(kind!);
    return ExcludeSemantics(
      child: SizedBox(
        width: 48,
        height: 48,
        child: Column(
          children: [
            for (var row = 0; row < 2; row++)
              Expanded(
                child: Row(
                  children: [
                    for (var col = 0; col < 2; col++)
                      Expanded(
                        child: ColoredBox(
                          color: colours[row * 2 + col],
                          child: const SizedBox.expand(),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class ThemeSelectionPage extends StatefulWidget {
  const ThemeSelectionPage({super.key, required this.store});
  final DiaryStore store;
  @override
  State<ThemeSelectionPage> createState() => _ThemeSelectionPageState();
}

class _ThemeSelectionPageState extends State<ThemeSelectionPage> {
  UiThemeKind? _selected;
  bool _saving = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _selected = widget.store.state.settings.uiTheme;
  }

  Future<void> _save() async {
    if (_saving || _selected?.premium == true) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.store.updateSettings(
        (settings) => {
          'uiTheme': uiThemeUpdate(settings.fields['uiTheme'], _selected),
        },
      );
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) setState(() => _error = '配色を保存できませんでした。もう一度お試しください。');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final premium = _selected?.premium == true;
    return Theme(
      data: DiaryTheme.forKind(_selected),
      child: Builder(
        builder: (context) => PopScope(
          canPop: !_saving,
          child: Scaffold(
            appBar: AppBar(
              title: const Text('カラーテーマ'),
              leading: BackButton(
                onPressed: _saving ? null : () => Navigator.pop(context),
              ),
            ),
            body: Padding(
              padding: const EdgeInsets.all(12),
              child: FixedItemPages(
                key: const ValueKey('theme-options'),
                count: UiThemeKind.values.length + 2,
                single: true,
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return FixedTextPages(
                      text: !widget.store.state.settings.hasSupportedUiTheme
                          ? '保存されている配色は現在表示できないため、これまでの配色で表示しています。'
                          : '配色を選んでプレビューできます。決定するまで、ほかの画面の配色は変わりません。',
                    );
                  }
                  final kind = index == 1
                      ? null
                      : UiThemeKind.values[index - 2];
                  return InkWell(
                    key: ValueKey('theme-${kind?.name ?? 'classic'}'),
                    onTap: _saving
                        ? null
                        : () => setState(() {
                            _selected = kind;
                            _error = null;
                          }),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: FixedTextPages(
                            text:
                                '${_error ?? ''}\n${kind?.label ?? 'これまでの配色'}\n${kind?.premium == true ? 'プレミアム・プレビュー' : '利用できます'}${premium ? '\nこの配色はプレビューのみです。料金・購入の提供は準備中です。' : ''}',
                          ),
                        ),
                        SizedBox(
                          height: 48,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              ThemeSwatch(kind: kind),
                              if (kind?.premium == true) const PremiumMark(),
                              if (_selected == kind)
                                const Icon(Icons.check_circle),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            bottomNavigationBar: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (premium) ...[
                      OutlinedButton(
                        onPressed: _saving
                            ? null
                            : () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => const PremiumPlanPage(),
                                ),
                              ),
                        child: const Text('プレミアムプランについて'),
                      ),
                    ] else
                      FilledButton(
                        key: const ValueKey('theme-save'),
                        onPressed: _saving ? null : _save,
                        child: Text(_saving ? '保存しています' : 'この配色を使う'),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
