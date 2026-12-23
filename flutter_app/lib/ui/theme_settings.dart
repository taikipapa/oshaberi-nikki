import 'settings_divider.dart';

import 'package:material_ui/material_ui.dart';

import '../data/diary_store.dart';
import '../services/banner_guard.dart';
import '../services/ads.dart';
import '../services/premium_access.dart';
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
    this.chooseCharacter,
    this.billing,
  });
  final DiaryStore store;
  final VoidCallback onChange;
  final Future<void> Function() chooseTheme;
  final VoidCallback? chooseCharacter;
  final Subscription? billing;
  @override
  State<PremiumPlanPage> createState() => _PremiumPlanPageState();
}

class _PremiumPlanPageState extends State<PremiumPlanPage> {
  bool _locked = false;
  bool _startingPurchase = false;
  bool get _busy => _locked || _billing.busy;
  late final Subscription _billing = widget.billing ?? subscription;
  @override
  void initState() {
    super.initState();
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
    _billing.removeListener(_changed);
    super.dispose();
  }

  Future<void> _transaction(bool restore, {Quote? displayed}) async {
    if (_busy || (!restore && (displayed == null || !_billing.canBuy))) return;
    // Reserve the action before the confirmation dialog or banner frame.
    setState(() => _locked = true);
    final String? message;
    try {
      if (ownerStoreTest && !restore) {
        final agreed = await showDialog<bool>(
          context: context,
          builder: (dialog) => AlertDialog(
            key: const ValueKey('owner-store-confirm'),
            title: const Text('ストアのテスト購入'),
            content: const Text(
              playTesterConfirmed
                  ? 'Google Play のライセンステスター本人専用です\n次の決済画面でテストカードの表示を確認してください\n通常の支払い方法が出たら確定せずキャンセルしてください'
                  : '本人用TestFlightのApple Sandboxで購入を試します\n通常の購入画面が出たら確定せずキャンセルしてください',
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
            !_billing.canBuy ||
            ModalRoute.of(context)?.isCurrent != true) {
          return;
        }
      }
      if (!restore) setState(() => _startingPurchase = true);
      message = await BannerScope.system(
        context,
        () => restore
            ? _billing.restore()
            : _billing.buy(
                displayed: displayed,
                stillVisible: () =>
                    mounted && ModalRoute.of(context)?.isCurrent == true,
              ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _locked = false;
          _startingPurchase = false;
        });
      }
    }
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
            '有効な購入が見つかりません\nストアで却下またはキャンセルを確認した場合だけ承認待ちを解除してください\n新たな購入は行いません',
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
        title: Text(message!),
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
    if (await BannerScope.system(context, _billing.manage)) {
      if (ownerStoreTest && mounted) await _billing.refresh();
    } else if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('ストアの定期購入管理を開けませんでした')));
    }
  }

  static const _benefits = [
    (
      Icons.cloud_off_outlined,
      'オフラインでも最大3日間',
      'オンラインでの加入確認が必要です',
      'オフラインでも最大3日間',
    ),
    (Icons.insights_rounded, 'データ分析', '日ごとや曜日ごとの点数を振り返れます', '点数のデータ分析'),
    (Icons.mic_none, '音声入力の延長と再開', '途中で止めても続きから話せます', '音声入力の延長と再開'),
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
    final checking = _billing.checkout == CheckoutStage.verifying;
    final purchasing = _startingPurchase || _billing.checkout != null;
    final active = _billing.active && !purchasing;
    final live = _billing.configured;
    final offer =
        live &&
            _billing.checked &&
            !_billing.pending &&
            !_billing.busy &&
            !active
        ? _billing.quote
        : null;
    final status = _billing.status;
    final end = status?.expires?.toLocal();
    final until = end == null ? '' : '${end.year}/${end.month}/${end.day}';
    final thanking = active && !status!.trial;
    final label = !active
        ? ''
        : thanking
        ? 'ご加入いただき\nありがとうございます'
        : status!.renews && end != null
        ? '無料体験中\n次回更新日 $until'
        : '無料体験中  期限 $until';
    final memberBusy = _locked || _billing.memberActionBusy;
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
        bottom: const SettingsDivider(),
        centerTitle: true,
        titleSpacing: 0,
        // Balance the back button so the title stays centred at large text sizes.
        actions: const [SizedBox(width: kToolbarHeight)],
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
                      : '月額プラン',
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
                      offer?.trialPeriod != null
                          ? '初回${offer!.trialPeriod}無料'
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
                  final offline = icon == Icons.cloud_off_outlined;
                  final characters = icon == Icons.people_outline;
                  final interactive =
                      active &&
                      (characters || icon == Icons.color_lens_outlined);
                  final name = interactive
                      ? (characters ? 'キャラクターを選ぶ' : 'カラーテーマを選ぶ')
                      : (compact ? short : title);
                  final row = Row(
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
                                name,
                                style: TextStyle(
                                  fontSize: compact ? 15 : 17,
                                  fontWeight: FontWeight.w600,
                                  height: 1.3,
                                ),
                              ),
                              if (!compact && !interactive) ...[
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
                      if (interactive || offline) ...[
                        const SizedBox(width: 8),
                        const Icon(Icons.chevron_right_rounded, size: 26),
                      ],
                    ],
                  );
                  if (offline) {
                    return Expanded(
                      child: Semantics(
                        button: true,
                        hint: 'オフライン利用の条件を表示',
                        child: InkWell(
                          onTap: () => showDialog<void>(
                            context: context,
                            builder: (dialog) => AlertDialog(
                              scrollable: true,
                              insetPadding: const EdgeInsets.all(12),
                              title: const Text('利用条件'),
                              content: const Text(
                                '無料プランは\nネット接続が必要です\n\nプレミアムは\n無料体験中も\nオンラインでの\n最終加入確認から\n最大72時間使えます\n購読期限内に限ります\n\n加入や時刻が不明な時は\n接続してから\n再試行してください',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(dialog),
                                  child: const Text('閉じる'),
                                ),
                              ],
                            ),
                          ),
                          child: SizedBox.expand(child: row),
                        ),
                      ),
                    );
                  }
                  if (!interactive) return Expanded(child: row);
                  return Expanded(
                    child: Semantics(
                      button: true,
                      child: InkWell(
                        key: ValueKey(
                          characters ? 'premium-character' : 'premium-theme',
                        ),
                        borderRadius: BorderRadius.circular(12),
                        onTap: () {
                          if (!_billing.active ||
                              _locked ||
                              ModalRoute.of(context)?.isCurrent != true) {
                            return;
                          }
                          if (characters) {
                            widget.chooseCharacter?.call();
                          } else {
                            widget.chooseTheme();
                          }
                        },
                        child: SizedBox.expand(child: row),
                      ),
                    ),
                  );
                }

                return Padding(
                  padding: EdgeInsets.symmetric(horizontal: side),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        flex: thanking || compact ? 3 : 5,
                        child: Center(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: active
                                ? Padding(
                                    padding: EdgeInsets.symmetric(
                                      vertical: thanking ? 7 : 0,
                                    ),
                                    child: Text(
                                      label,
                                      textAlign: TextAlign.center,
                                      maxLines: thanking ? 2 : null,
                                      style: TextStyle(
                                        color: thanking
                                            ? premiumThanksInk(
                                                theme.scaffoldBackgroundColor,
                                              )
                                            : null,
                                        height: thanking ? 1.35 : null,
                                        fontSize: 23,
                                        fontWeight: FontWeight.bold,
                                      ),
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
                            'ストア（テスト） ${active
                                ? "加入中"
                                : !_billing.checked
                                ? "未確認"
                                : pending
                                ? "承認待ち"
                                : "未加入"}',
                            key: const ValueKey('store-entitlement-status'),
                          ),
                        ),
                      if (live && !active)
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            !purchasing && _billing.pending
                                ? 'お支払いの承認を待っています'
                                : _billing.problem ??
                                      (offer?.trialPeriod != null
                                          ? '無料体験後は月額${offer!.price}で自動更新\n解約はストアの定期購入管理から行えます'
                                          : offer == null
                                          ? '購入条件はストアで確認します'
                                          : '毎月自動更新\n解約はストアで行えます'),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      SizedBox(height: compact ? 6 : 18),
                      if (active) ...[
                        SizedBox(
                          height: 48,
                          child: TextButton(
                            style: linkStyle,
                            onPressed: memberBusy ? null : _storeManagement,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text('ストアで契約管理・解約'),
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
                                : pending
                                ? () => _transaction(true)
                                : retry
                                ? _billing.refresh
                                : _billing.canBuy
                                ? () => _transaction(false, displayed: offer)
                                : null,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: purchasing
                                  ? Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        SizedBox.square(
                                          dimension: 18,
                                          child: CircularProgressIndicator(
                                            color: ink,
                                            strokeWidth: 2,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          checking ? '購入内容を確認中…' : '読み込み中…',
                                          style: const TextStyle(
                                            fontSize: 18,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ],
                                    )
                                  : Text(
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
    this.inPlanRoute = false,
    this.chooseCharacter,
    required this.onChange,
  });
  final DiaryStore store;
  final VoidCallback onChange;
  final ValueChanged<UiThemeKind?> onPreview;
  final bool inPlanRoute;
  final VoidCallback? chooseCharacter;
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
          if (subscription.active &&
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
          _error = '配色を保存できませんでした\nもう一度お試しください';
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
              chooseCharacter: () {
                Navigator.of(plan).pop();
                Navigator.of(context).pop(false);
                widget.chooseCharacter?.call();
              },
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
          padding: EdgeInsets.fromLTRB(
            8,
            8,
            8,
            widget.inPlanRoute ? 8 : DiaryAdBanner.reservedHeight + 8,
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
