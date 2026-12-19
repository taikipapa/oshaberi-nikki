import 'package:material_ui/material_ui.dart';

import '../data/diary_store.dart';
import '../services/ads.dart';
import '../services/premium_test.dart';
import '../services/subscription.dart';
import '../domain/additional_cast.dart';
import '../domain/ui_theme.dart';
import 'theme.dart';
import 'theme_catalog.dart';
import 'settings_support.dart';
import 'terms.dart';

Future<bool?> showPremiumOffer(BuildContext context, String title) =>
    showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        scrollable: true,
        icon: const PremiumMark(size: 36),
        title: Text(title),
        contentPadding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 24),
              child: Text('プレミアムプランの特典です', textAlign: TextAlign.center),
            ),
            const SizedBox(height: 20),
            FilledButton(
              style: FilledButton.styleFrom(
                textStyle: Theme.of(dialog).textTheme.labelLarge,
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 12,
                ),
              ),
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('プレミアムプランに加入する', textAlign: TextAlign.center),
            ),
            const SizedBox(height: 4),
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('閉じる'),
            ),
          ],
        ),
      ),
    );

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

class PremiumPlanPage extends StatefulWidget {
  const PremiumPlanPage({
    super.key,
    required this.store,
    required this.onChange,
    required this.chooseTheme,
    this.billing,
    this.allowSimulation = true,
  });
  final DiaryStore store;
  final VoidCallback onChange;
  final Future<void> Function() chooseTheme;
  final Subscription? billing;
  final bool allowSimulation;
  @override
  State<PremiumPlanPage> createState() => _PremiumPlanPageState();
}

class _PremiumPlanPageState extends State<PremiumPlanPage> {
  bool get _switchAvailable => premiumTestAvailable && widget.allowSimulation;
  bool get _simulation => _switchAvailable && !ownerStoreTest;
  bool get _busy => _saving || (!_simulation && _billing.busy);
  late final Subscription _billing = widget.billing ?? subscription;
  @override
  void initState() {
    super.initState();
    if (_simulation) return;
    _billing.addListener(_changed);
    if (_billing.configured && !_billing.busy) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _billing.refresh();
      });
    }
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    if (!_simulation) _billing.removeListener(_changed);
    super.dispose();
  }

  Future<void> _transaction(bool restore) async {
    if (_simulation || _busy || _billing.active && !restore) return;
    if (ownerStoreTest && !restore) {
      final agreed = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          key: const ValueKey('owner-store-confirm'),
          title: const Text('ストアのテスト購入'),
          content: const Text(
            playTesterConfirmed
                ? 'Google Play のライセンステスター本人専用です。次の決済画面でテストカードの表示を確認してください。通常の支払い方法が出たら確定せずキャンセルしてください。'
                : '本人用TestFlightのApple Sandboxで購入を試します。通常の購入画面が出たら確定せずキャンセルしてください。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('キャンセル'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('決済画面へ'),
            ),
          ],
        ),
      );
      if (!mounted ||
          agreed != true ||
          _busy ||
          !_billing.canBuy ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
    }
    final message = await (restore
        ? _billing.restore()
        : _billing.buy(
            stillVisible: () =>
                mounted && ModalRoute.of(context)?.isCurrent == true,
          ));
    if (!mounted ||
        message == null ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    if (restore && _billing.canResolvePending) {
      final declined = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('申請の結果を確認してください'),
          content: const Text(
            '有効な購入が見つかりません。ストアで却下またはキャンセルを確認した場合だけ承認待ちを解除してください。新たな購入は行いません。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('承認を待つ'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('却下・取消を確認済み'),
            ),
          ],
        ),
      );
      if (mounted && declined == true) await _billing.confirmDeclined();
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('閉じる'),
          ),
        ],
      ),
    );
  }

  Future<void> _storeManagement() async {
    if (_simulation) return;
    if (await _billing.manage()) {
      if (ownerStoreTest && mounted) await _billing.refresh();
    } else if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('ストアの定期購入管理を開けませんでした。')));
    }
  }

  bool _saving = false;
  bool get _active =>
      _switchAvailable && testPremium(widget.store.state.settings);

  Future<void> _simulatePurchase() async {
    if (!_simulation ||
        _saving ||
        _active ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        key: const ValueKey('premium-simulation-confirm'),
        title: const FittedBox(
          fit: BoxFit.scaleDown,
          child: Text('プレミアム加入テスト'),
        ),
        content: const Text(
          'テストでプレミアムをONにしますか？実際の課金や契約はありません。右上のスイッチでいつでもOFFに戻せます。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('キャンセル'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              textStyle: Theme.of(dialog).textTheme.labelLarge,
            ),
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('テストを開始'),
          ),
        ],
      ),
    );
    if (confirmed == true &&
        mounted &&
        ModalRoute.of(context)?.isCurrent == true) {
      await _toggle(true);
    }
  }

  Future<void> _toggle(bool enabled) async {
    if (!_switchAvailable || _saving || enabled == _active) return;
    final notifyShell = widget.onChange;
    setState(() => _saving = true);
    try {
      await widget.store.updateSettings(
        (current) => premiumTestUpdate(current, enabled),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('テスト設定を保存できませんでした。再試行してください。')),
        );
      }
      return;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    notifyShell();
    if (ownerStoreTest ||
        !mounted ||
        !enabled ||
        !_active ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        icon: const PremiumMark(size: 42),
        title: const FittedBox(
          fit: BoxFit.scaleDown,
          child: Text('プレミアムへようこそ'),
        ),
        content: const Text(
          '購入完了のテストです。実際の課金はありません。',
          textAlign: TextAlign.center,
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          FilledButton(
            style: FilledButton.styleFrom(
              textStyle: Theme.of(dialog).textTheme.labelLarge,
            ),
            onPressed: () => Navigator.pop(dialog),
            child: const Text('はじめる'),
          ),
        ],
      ),
    );
  }

  Future<void> _manage() async {
    if (_saving || !_active) return;
    final end = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const FittedBox(fit: BoxFit.scaleDown, child: Text('契約管理（テスト）')),
        content: const Text('テストを終了して無料プランに戻りますか？実際の契約や解約は行いません。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('キャンセル'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              textStyle: Theme.of(dialog).textTheme.labelLarge,
            ),
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('テストを終了'),
          ),
        ],
      ),
    );
    if (mounted && end == true) await _toggle(false);
  }

  static const _benefits = [
    (Icons.insights_rounded, 'データ分析', '日ごとや曜日ごとの点数を振り返れます', '点数のデータ分析'),
    (Icons.block, '広告なし', 'バナーや動画広告を表示しません', '広告なし'),
    (
      Icons.people_outline,
      'すべてのキャラクター',
      '全$availableCharacterCount体を自由に選べます',
      '全$availableCharacterCount体のキャラクター',
    ),
    (Icons.color_lens_outlined, 'カラーテーマ追加', '25種類のプレミアム配色', 'カラーテーマを25種類追加'),
  ];

  @override
  Widget build(BuildContext context) {
    final paid = !_simulation && _billing.active;
    final active = (_simulation && _active) || paid;
    final live = !_simulation && _billing.configured;
    final offer = _billing.quote;
    final status = _billing.status;
    final end = status?.expires?.toLocal();
    final until = end == null ? '' : '${end.year}/${end.month}/${end.day}';
    final label = paid
        ? '${status!.trial ? "無料体験中" : "加入中"}  ${status.renews ? "次回更新" : "期限"} $until'
        : '加入中（テスト）';
    final pending = live && _billing.pending;
    final retry = live && _billing.problem != null;
    final theme = Theme.of(context);
    final colours = DiaryTheme.colours(context);
    final classic = colours == DiaryTheme.classicColours;
    final accent = classic ? DiaryTheme.accent : theme.colorScheme.primary;
    final ink = classic ? DiaryTheme.ink : theme.colorScheme.onPrimary;
    final linkStyle = TextButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      minimumSize: const Size(48, 48),
      side: BorderSide.none,
    );
    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        titleSpacing: 0,
        actions: [
          SizedBox(
            width: 56,
            child: _switchAvailable
                ? Tooltip(
                    message: ownerStoreTest ? '特典の試用のみ・契約は変更しません' : 'プレミアムテスト',
                    child: Switch(
                      key: const ValueKey('premium-test-switch'),
                      value: _active,
                      onChanged: _saving ? null : _toggle,
                    ),
                  )
                : null,
          ),
        ],
        title: const Padding(
          padding: EdgeInsets.symmetric(horizontal: 6),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                PremiumMark(size: 26),
                SizedBox(width: 4),
                Text(
                  'プレミアムプラン',
                  key: ValueKey('premium-title'),
                  style: TextStyle(fontSize: 21, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: LayoutBuilder(
              builder: (context, size) {
                final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
                final compact =
                    size.maxHeight < 430 || size.maxHeight < 385 * scale;
                final side = size.maxWidth < 350 ? 14.0 : 24.0;
                final price = Text(
                  live
                      ? (offer == null
                            ? (_billing.busy ? '確認中…' : '月額プラン')
                            : '月額${offer.price}')
                      : '月額300円',
                  style: TextStyle(
                    fontSize: compact ? 23 : 32,
                    fontWeight: FontWeight.w700,
                    height: 1.2,
                  ),
                );
                final trial = DecoratedBox(
                  decoration: BoxDecoration(
                    color: colours.selected,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: compact ? 10 : 16,
                      vertical: compact ? 5 : 8,
                    ),
                    child: Text(
                      !live || offer?.trial == true
                          ? '初回1か月無料'
                          : pending
                          ? '承認待ち'
                          : offer == null
                          ? 'ストアで確認'
                          : '毎月自動更新',
                      style: TextStyle(
                        fontSize: compact ? 14 : 16,
                        fontWeight: FontWeight.w600,
                        height: 1.2,
                        color:
                            uiContrast(
                                  theme.colorScheme.onSurface,
                                  colours.selected,
                                ) >=
                                4.5
                            ? theme.colorScheme.onSurface
                            : uiForeground(colours.selected),
                      ),
                    ),
                  ),
                );
                Widget benefit((IconData, String, String, String) item) {
                  final (icon, title, detail, short) = item;
                  return Expanded(
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: compact ? 15 : 21,
                          backgroundColor: colours.selected,
                          foregroundColor:
                              uiContrast(
                                    theme.colorScheme.primary,
                                    colours.selected,
                                  ) >=
                                  3
                              ? theme.colorScheme.primary
                              : uiForeground(colours.selected),
                          child: Icon(icon, size: compact ? 20 : 24),
                        ),
                        SizedBox(width: compact ? 10 : 14),
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  compact ? short : title,
                                  style: TextStyle(
                                    fontSize: compact ? 15 : 17,
                                    fontWeight: FontWeight.w600,
                                    height: 1.3,
                                  ),
                                ),
                                if (!compact) ...[
                                  const SizedBox(height: 3),
                                  Text(
                                    detail,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      height: 1.35,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }

                return Padding(
                  padding: EdgeInsets.symmetric(horizontal: side),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Divider(height: 1),
                      Expanded(
                        flex: compact ? 3 : 5,
                        child: Center(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: active
                                ? Text(
                                    label,
                                    style: TextStyle(
                                      fontSize: 23,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  )
                                : compact
                                ? Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      price,
                                      const SizedBox(width: 12),
                                      trial,
                                    ],
                                  )
                                : Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      price,
                                      const SizedBox(height: 10),
                                      trial,
                                    ],
                                  ),
                          ),
                        ),
                      ),
                      Expanded(
                        flex: compact ? 8 : 9,
                        child: Column(
                          children: [
                            for (final item in _benefits) benefit(item),
                          ],
                        ),
                      ),
                      if (ownerStoreTest)
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            '特典の試用 ${_active ? "ON" : "OFF"}　ストア ${paid
                                ? "加入中"
                                : !_billing.checked
                                ? "未確認"
                                : pending
                                ? "承認待ち"
                                : "未加入"}',
                            key: const ValueKey('owner-store-status'),
                          ),
                        ),
                      if (live && !active)
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            _billing.pending
                                ? 'お支払いの承認を待っています。'
                                : _billing.problem ??
                                      (offer?.trial == true
                                          ? '無料体験後は月額${offer!.price}で自動更新。\n解約はストアの定期購入管理から行えます。'
                                          : '毎月自動更新。解約はストアで行えます。'),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      SizedBox(height: compact ? 6 : 18),
                      if (active) ...[
                        SizedBox(
                          height: compact ? 48 : 54,
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              textStyle: theme.textTheme.labelLarge?.copyWith(
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            onPressed: _saving ? null : widget.chooseTheme,
                            icon: const Icon(Icons.palette_outlined),
                            label: const FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text('色を変更'),
                            ),
                          ),
                        ),
                        SizedBox(
                          height: 48,
                          child: TextButton(
                            style: linkStyle,
                            onPressed: _busy
                                ? null
                                : paid
                                ? _storeManagement
                                : _manage,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                paid ? 'ストアで契約管理・解約' : '契約管理・解約（テスト）',
                              ),
                            ),
                          ),
                        ),
                      ] else ...[
                        SizedBox(
                          height: compact ? 48 : 54,
                          child: FilledButton(
                            key: const ValueKey('premium-buy'),
                            style: FilledButton.styleFrom(
                              disabledBackgroundColor: accent,
                              disabledForegroundColor: ink,
                              textStyle: theme.textTheme.labelLarge,
                              minimumSize: Size.zero,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                            onPressed: _busy
                                ? null
                                : _simulation
                                ? _simulatePurchase
                                : pending
                                ? () => _transaction(true)
                                : retry
                                ? _billing.refresh
                                : _billing.canBuy
                                ? () => _transaction(false)
                                : null,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                pending
                                    ? '承認待ち・購入を復元'
                                    : retry
                                    ? 'ストアを再確認'
                                    : live && !_billing.sales
                                    ? '販売準備中'
                                    : live && _billing.busy
                                    ? '確認中…'
                                    : ownerStoreTest
                                    ? 'ストアでテスト購入'
                                    : '購入する',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                        ),
                        SizedBox(
                          height: 48,
                          child: TextButton(
                            key: const ValueKey('premium-restore'),
                            style: linkStyle,
                            onPressed: _busy
                                ? null
                                : live
                                ? () => _transaction(true)
                                : () => preparedFeature(context, '購入を復元'),
                            child: const FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text('購入を復元'),
                            ),
                          ),
                        ),
                      ],
                      const Divider(height: 1),
                      Row(
                        children: [
                          Expanded(
                            flex: 2,
                            child: TextButton(
                              style: linkStyle,
                              onPressed: () => openTerms(context),
                              child: const FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text('利用規約'),
                              ),
                            ),
                          ),
                          Expanded(
                            flex: 3,
                            child: TextButton(
                              style: linkStyle,
                              onPressed: () =>
                                  confirmSite(context, DiarySite.privacy),
                              child: const FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text('プライバシーポリシー'),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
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
    required this.onChange,
  });
  final DiaryStore store;
  final VoidCallback onChange;
  final ValueChanged<UiThemeKind?> onPreview;
  @override
  State<ThemeSelectionPage> createState() => _ThemeSelectionPageState();
}

class _ThemeSelectionPageState extends State<ThemeSelectionPage> {
  @override
  void dispose() {
    subscription.removeListener(_accessChanged);
    super.dispose();
  }

  void _accessChanged() {
    if (!mounted) return;
    if (_selected?.premium == true &&
        !hasPremium(widget.store.state.settings)) {
      _selected = effectiveTheme(widget.store.state.settings);
      widget.onPreview(_selected);
    }
    setState(() {});
  }

  late UiThemeKind? _selected = effectiveTheme(widget.store.state.settings);
  final _current = GlobalKey();
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    subscription.addListener(_accessChanged);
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
        if (_selected?.premium == true && !hasPremium(settings)) {
          throw StateError('Theme is unavailable');
        }
        return {
          if (!simulationBuild &&
              subscription.active &&
              _selected?.premium == true &&
              settings.uiTheme?.premium != true)
            'freeThemeBeforeSubscription': settings.fields['uiTheme'],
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

  bool _showingOffer = false;

  Future<void> _offer() async {
    if (_showingOffer || _saving) return;
    _showingOffer = true;
    try {
      final join = await showPremiumOffer(context, 'カラーテーマ');
      if (!mounted || join != true) return;
      // Keep the original panel mounted, including its draft and scroll offset.
      if (!hasPremium(widget.store.state.settings)) {
        await Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (plan) => PremiumPlanPage(
              store: widget.store,
              onChange: widget.onChange,
              chooseTheme: () async => Navigator.of(plan).pop(),
            ),
          ),
        );
      }
      if (!mounted) return;
      _accessChanged();
      widget.onPreview(_selected);
    } finally {
      _showingOffer = false;
    }
  }

  Widget _option(UiThemeKind? kind, Color accent) {
    final locked =
        kind?.premium == true && !hasPremium(widget.store.state.settings);
    final selected = kind == _selected;
    return Semantics(
      key: ValueKey('theme-${kind?.name ?? 'classic'}'),
      selected: selected,
      button: true,
      enabled: !_saving,
      hint: locked ? 'プレミアムプランの特典です' : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _saving
            ? null
            : locked
            ? _offer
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
