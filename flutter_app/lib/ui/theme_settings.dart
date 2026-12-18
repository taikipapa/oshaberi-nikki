import 'package:material_ui/material_ui.dart';

import '../data/diary_store.dart';
import '../services/ads.dart';
import '../services/premium_test.dart';
import '../domain/ui_theme.dart';
import 'theme.dart';
import 'fixed_pages.dart';
import 'theme_catalog.dart';
import 'settings_support.dart';
import 'terms.dart';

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
        onPressed: () => openTerms(context),
        child: const Text('利用規約'),
      ),
      TextButton(
        onPressed: () => confirmSite(context, DiarySite.privacy),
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
            style: TextStyle(
              fontSize: 24,
              height: 1.25,
              fontWeight: FontWeight.w500,
            ),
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
            style: const TextStyle(fontSize: 12, height: 1.35),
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
            const Color(0xff604b2a),
            DiaryTheme.accent,
          ]
        : themeSwatchColours(kind!);
    return ExcludeSemantics(
      child: SizedBox(
        width: 64,
        height: 64,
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
  const ThemeSelectionPage({
    super.key,
    required this.store,
    required this.onPreview,
  });
  final DiaryStore store;
  final ValueChanged<UiThemeKind?> onPreview;
  @override
  State<ThemeSelectionPage> createState() => _ThemeSelectionPageState();
}

class _ThemeSelectionPageState extends State<ThemeSelectionPage> {
  late UiThemeKind? _selected = effectiveTheme(widget.store.state.settings);
  final _current = GlobalKey();
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final current = _current.currentContext;
      if (current != null) Scrollable.ensureVisible(current, alignment: .5);
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    if (_selected == effectiveTheme(widget.store.state.settings)) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.store.updateSettings((settings) {
        if (_selected?.premium == true && !testPremium(settings)) {
          throw StateError('Theme is unavailable');
        }
        return {
          'uiTheme': uiThemeUpdate(settings.fields['uiTheme'], _selected),
        };
      });
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = '配色を保存できませんでした。もう一度お試しください。';
        });
      }
    }
  }

  Widget _option(UiThemeKind? kind, Color accent) {
    final locked =
        kind?.premium == true && !testPremium(widget.store.state.settings);
    final selected = kind == _selected;
    return Semantics(
      key: ValueKey('theme-${kind?.name ?? 'classic'}'),
      selected: selected,
      button: true,
      enabled: !locked && !_saving,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: locked || _saving
            ? null
            : () {
                setState(() {
                  _selected = kind;
                  _error = null;
                });
                widget.onPreview(kind);
              },
        child: SizedBox(
          key: selected ? _current : null,
          width: 108,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 68,
                height: 68,
                foregroundDecoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: selected ? accent : Colors.black45,
                    width: selected ? 3 : 1,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ThemeSwatch(kind: kind),
                    if (locked)
                      const ColoredBox(
                        color: Colors.black54,
                        child: Center(child: PremiumMark(size: 36)),
                      ),
                    if (selected)
                      const Positioned(
                        top: 6,
                        right: 6,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.check_circle,
                            color: Colors.black87,
                            size: 18,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 5),
              Text(
                kind?.label ?? 'クラシック',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = DiaryTheme.forKind(_selected);
    final classic = _selected == null;
    final accent = classic ? DiaryTheme.accent : theme.colorScheme.primary;
    return PopScope(
      canPop: !_saving,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            8,
            8,
            8,
            DiaryAdBanner.reservedHeight + 8,
          ),
          child: Align(
            alignment: Alignment.bottomCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 540),
              child: Theme(
                data: theme,
                child: Material(
                  key: const ValueKey('theme-panel'),
                  color: classic ? Colors.white : theme.colorScheme.surface,
                  elevation: 0,
                  borderRadius: BorderRadius.circular(16),
                  clipBehavior: Clip.antiAlias,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Padding(
                          padding: EdgeInsets.all(16),
                          child: Text(
                            'カラーテーマを変更',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 19,
                            ),
                          ),
                        ),
                        const Divider(height: 1),
                        SingleChildScrollView(
                          key: const ValueKey('theme-options'),
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _option(null, accent),
                              for (final kind in UiThemeKind.values)
                                _option(kind, accent),
                            ],
                          ),
                        ),
                        if (_error != null)
                          Text(_error!, textAlign: TextAlign.center),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                          child: Row(
                            children: [
                              Expanded(
                                child: TextButton(
                                  style: TextButton.styleFrom(
                                    foregroundColor:
                                        theme.colorScheme.onSurface,
                                    textStyle: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15,
                                    ),
                                    side: BorderSide.none,
                                  ),
                                  onPressed: _saving
                                      ? null
                                      : () => Navigator.pop(context),
                                  child: Text(
                                    'キャンセル',
                                    style: theme.textTheme.labelLarge?.copyWith(
                                      color: theme.colorScheme.onSurface,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: FilledButton(
                                  key: const ValueKey('theme-save'),
                                  style: FilledButton.styleFrom(
                                    shape: const StadiumBorder(),
                                    backgroundColor: accent,
                                    foregroundColor: classic
                                        ? const Color(0xff493414)
                                        : theme.colorScheme.onPrimary,
                                  ),
                                  onPressed: _saving ? null : _save,
                                  child: Text(
                                    '決定',
                                    style: theme.textTheme.labelLarge?.copyWith(
                                      color: classic
                                          ? const Color(0xff493414)
                                          : theme.colorScheme.onPrimary,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
