import 'package:material_ui/material_ui.dart';

import '../data/diary_store.dart';
import '../services/premium_test.dart';
import '../domain/ui_theme.dart';
import 'theme.dart';
import 'fixed_pages.dart';
import 'theme_catalog.dart';
import 'settings_support.dart';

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
  const PremiumPlanPage({super.key, this.store});
  final DiaryStore? store;
  @override
  Widget build(BuildContext context) {
    final testing = store != null && testPremium(store!.state.settings);
    final items = <Widget>[
      const PremiumBenefit(Icons.block, '広告なし', 'バナーや動画広告を表示しません'),
      const PremiumBenefit(Icons.people_outline, 'すべてのキャラクター', '全20体を自由に選べます'),
      const PremiumBenefit(
        Icons.color_lens_outlined,
        'カラーテーマ追加',
        '25種類のプレミアム配色',
      ),
      FilledButton(
        key: const ValueKey('premium-buy'),
        onPressed: () => preparedFeature(context, '購入は準備中'),
        child: const Text('購入は準備中'),
      ),
      OutlinedButton(
        key: const ValueKey('premium-restore'),
        onPressed: () => preparedFeature(context, '購入を復元'),
        child: const Text('購入を復元'),
      ),
      TextButton(
        onPressed: () => preparedFeature(context, '利用規約'),
        child: const Text('利用規約'),
      ),
      TextButton(
        onPressed: () => preparedFeature(context, 'プライバシーポリシー'),
        child: const Text('プライバシーポリシー'),
      ),
    ];
    return Scaffold(
      appBar: AppBar(),
      body: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxHeight < 450 ||
              MediaQuery.textScalerOf(context).scale(1) > 1.2) {
            return CompactPremiumContent(testing: testing, items: items);
          }
          return SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const PremiumMark(size: 26),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'プレミアムプラン',
                          key: const ValueKey('premium-title'),
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                      ),
                      const SizedBox(width: 34),
                    ],
                  ),
                  const Divider(height: 20),
                  Center(
                    child: Text(
                      testing ? '現在：プレミアムプラン（テスト用）' : '現在：無料プラン',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Center(
                    child: Text(
                      '月額300円',
                      style: TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Center(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Theme.of(context).brightness == Brightness.dark
                            ? const Color(0xff43391d)
                            : const Color(0xfff5eac1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 6,
                        ),
                        child: Text(
                          '初回1か月無料',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                            color:
                                Theme.of(context).brightness == Brightness.dark
                                ? const Color(0xfff4d979)
                                : const Color(0xff64500c),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    '購入の提供は準備中です\n現在は課金されません',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: FixedItemPages(
                      itemHeight: 72,
                      count: items.length,
                      itemBuilder: (_, i) => items[i],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class CompactPremiumContent extends StatelessWidget {
  const CompactPremiumContent({
    super.key,
    required this.testing,
    required this.items,
  });
  final bool testing;
  final List<Widget> items;
  @override
  Widget build(BuildContext context) {
    final sections = <Widget>[
      Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Text(
            '月額300円',
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.w500),
          ),
          const SizedBox(height: 6),
          DecoratedBox(
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.secondaryContainer,
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Text(
                '初回1か月無料',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            testing ? 'テスト中：プレミアム\n購入の提供は準備中です' : '無料プラン：購入は準備中\n現在は課金されません',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12),
          ),
        ],
      ),
      ...items,
    ];
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
        child: Column(
          children: [
            Row(
              children: [
                const PremiumMark(size: 26),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'プレミアムプラン',
                    key: const ValueKey('premium-title'),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                const SizedBox(width: 34),
              ],
            ),
            const Divider(height: 12, thickness: 1),
            Expanded(
              child: FixedItemPages(
                single: true,
                count: sections.length,
                itemBuilder: (_, i) => sections[i],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class PremiumBenefit extends StatelessWidget {
  const PremiumBenefit(this.icon, this.title, this.description, {super.key});
  final IconData icon;
  final String title, description;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 9),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Row(
          children: [
            SizedBox(
              width: 28,
              child: Icon(
                icon,
                size: 24,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(title, style: const TextStyle(fontSize: 16))),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(left: 40, top: 1),
          child: Text(
            description,
            style: TextStyle(
              fontSize: 13,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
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
    if (_saving ||
        (_selected?.premium == true &&
            !testPremium(widget.store.state.settings))) {
      return;
    }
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
    final premium =
        _selected?.premium == true && !testPremium(widget.store.state.settings);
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
                                '${_error ?? ''}\n${kind?.label ?? 'これまでの配色'}\n${kind?.premium == true ? 'プレミアム・プレビュー' : '利用できます'}${premium ? '\nこの配色はプレビューのみです。購入の提供は準備中です。初回1か月無料・以後月額300円の予定です。' : ''}',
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
                                  builder: (_) =>
                                      PremiumPlanPage(store: widget.store),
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
