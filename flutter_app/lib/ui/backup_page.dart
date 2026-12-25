import 'fit_text.dart';
import 'settings_divider.dart';

import 'dart:io' show Platform;
import 'dart:async';

import 'package:flutter/services.dart';

import 'package:material_ui/material_ui.dart';

import '../data/backup_data.dart';
import '../domain/models.dart' show DiaryState;
import '../data/diary_store.dart';
import '../services/backup_service.dart';
import '../services/banner_guard.dart';

String backupFailureMessage(BackupMode mode, [String? code]) {
  final reason = switch (code) {
    'access' => '保存先にアクセスできません\nフォルダの権限を確認して選び直してください',
    'space' => '空き容量が不足しています\n容量を空けてからもう一度保存してください',
    'conflict' => '同名のファイルを安全に更新できません\n別の空のフォルダを選んでください',
    'unsupported' => 'この保存先では安全に更新できません\n端末内の別のフォルダを選んでください',
    'interrupted' => '前回の処理を確認できません\n保存先のファイルを消さずにアクセスを確認してください',
    'verify' => '保存した内容を確認できません\n保存先を確認してもう一度お試しください',
    'timeout' => '処理の完了を確認できません\nしばらく待って保存先を確認してください',
    'busy' => 'バックアップを実行中です\n完了してからもう一度お試しください',
    _ => null,
  };
  if (reason != null) return reason;
  const common = 'バックアップの完了を確認できませんでした\n空き容量と保存先を確認してください';
  return mode == BackupMode.manual ? common : '$common\n自動保存先は選び直してください';
}

class _BackupWarning extends StatelessWidget {
  const _BackupWarning({required this.protected});
  final bool protected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = protected
        ? '機種変更や再インストールの前に\nパスワードを控えてください\n新しい端末や再インストール後は\n保存したパスワードを確認できません'
        : '日記は暗号化されず\nファイルを持つ人なら誰でも読めてしまいます';
    return Semantics(
      key: const ValueKey('backup-warning'),
      container: true,
      excludeSemantics: true,
      label: '注意\n$text',
      child: Container(
        decoration: BoxDecoration(
          color: colors.errorContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.warning_amber_rounded,
              color: colors.onErrorContainer,
              size: 22,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FitText(
                text,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: colors.onErrorContainer, height: 1.45),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<String?> _password(BuildContext context, bool saving) =>
    showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _Password(saving),
    );

class _Password extends StatefulWidget {
  const _Password(this.saving);
  final bool saving;
  @override
  State<_Password> createState() => _PasswordState();
}

class _PasswordState extends State<_Password> with WidgetsBindingObserver {
  final shown = <TextEditingController>{};
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && mounted) setState(shown.clear);
  }

  final first = TextEditingController(), again = TextEditingController();
  String? error;
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    first.dispose();
    again.dispose();
    super.dispose();
  }

  Widget field(TextEditingController c, String label) => TextField(
    controller: c,
    obscureText: !shown.contains(c),
    autofillHints: null,
    enableInteractiveSelection: false,
    enableSuggestions: false,
    autocorrect: false,
    enableIMEPersonalizedLearning: false,
    decoration: InputDecoration(
      labelText: label,
      suffixIcon: IconButton(
        tooltip: shown.contains(c) ? '入力を隠す' : '入力を表示',
        onPressed: () => setState(() {
          if (!shown.remove(c)) shown.add(c);
        }),
        icon: Icon(
          shown.contains(c)
              ? Icons.visibility_off_outlined
              : Icons.visibility_outlined,
        ),
      ),
    ),
  );
  void _submit() {
    if (!validPassword(first.text)) {
      setState(
        () => error = first.text.trim().runes.length < 12
            ? '12文字以上で入力してください'
            : 'パスワードが長すぎます\n短くしてください',
      );
      return;
    }
    if (widget.saving && first.text != again.text) {
      setState(() => error = 'パスワードが一致しません');
      return;
    }
    Navigator.pop(context, first.text);
  }

  @override
  Widget build(BuildContext context) {
    final cancel = TextButton(
      onPressed: () => Navigator.pop(context),
      child: const FittedBox(fit: BoxFit.scaleDown, child: Text('キャンセル')),
    );
    final submit = FilledButton(
      onPressed: _submit,
      child: Text(widget.saving ? '次へ' : '内容を確認'),
    );
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      scrollable: true,
      title: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(widget.saving ? 'パスワードを設定' : 'パスワードを入力'),
      ),
      contentPadding: const EdgeInsets.fromLTRB(20, 16, 20, 22),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.saving)
            const FittedBox(
              alignment: Alignment.centerLeft,
              fit: BoxFit.scaleDown,
              child: Text(
                '12文字以上で設定してください\nこの端末のアプリ内に保存します',
                style: TextStyle(fontSize: 16, height: 1.5),
              ),
            )
          else
            const Text('保存時のパスワードを入力してください'),
          const SizedBox(height: 26),
          field(first, 'パスワード'),
          if (widget.saving) ...[
            const SizedBox(height: 24),
            field(again, 'もう一度入力'),
          ],
          if (error != null) ...[
            const SizedBox(height: 14),
            Semantics(
              liveRegion: true,
              child: Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          ],
        ],
      ),
      actionsPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      actions: widget.saving
          ? [
              Row(
                children: [
                  Expanded(child: cancel),
                  const SizedBox(width: 12),
                  Expanded(child: submit),
                ],
              ),
            ]
          : [cancel, submit],
    );
  }
}

Widget _initialChoice(
  BuildContext c,
  VoidCallback fresh,
  VoidCallback restore,
  String? error,
) => AlertDialog(
  insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
  constraints: const BoxConstraints(minWidth: 344, maxWidth: 376),
  titlePadding: const EdgeInsets.fromLTRB(20, 22, 20, 0),
  title: const Text('日記を引き継ぎますか？'),
  contentPadding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
  content: error != null
      ? SingleChildScrollView(
          child: Semantics(liveRegion: true, child: Text(error)),
        )
      : const SingleChildScrollView(
          child: Text(
            'おしゃべりファイルから復元できます\n後で設定からも引き継げます',
            key: ValueKey('restore-explanation'),
          ),
        ),
  actionsPadding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
  actions: [
    Row(
      children: [
        Expanded(
          child: TextButton(
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
            ),
            onPressed: () => fresh(),
            child: const FittedBox(
              fit: BoxFit.scaleDown,
              child: Text('新しく始める'),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 1,
          child: FilledButton(
            style: FilledButton.styleFrom(
              textStyle: Theme.of(c).textTheme.labelLarge
                  ?.copyWith(fontSize: 16, fontWeight: FontWeight.bold),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 14),
            ),
            onPressed: () => restore(),
            child: const Text('引き継ぐ', textAlign: TextAlign.center),
          ),
        ),
      ],
    ),
  ],
);

Widget automaticBackupDialog(
  BuildContext c,
  String summary,
  String notice,
  ValueChanged<bool> choose,
) => AlertDialog(
  insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
  constraints: const BoxConstraints(minWidth: 344, maxWidth: 376),
  title: const Text('自動バックアップ', textAlign: TextAlign.center),
  content: SingleChildScrollView(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (notice.isNotEmpty) ...[Text(notice), const SizedBox(height: 12)],
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(summary, maxLines: 1, softWrap: false),
        ),
      ],
    ),
  ),
  // The entire space before the filled button belongs to the skip action.
  actionsPadding: const EdgeInsets.only(right: 16, bottom: 16),
  actions: [
    Row(
      children: [
        Expanded(
          flex: 44,
          child: TextButton(
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
            ),
            onPressed: () => choose(false),
            child: const Text('今回はしない', textAlign: TextAlign.center),
          ),
        ),
        Expanded(
          flex: 56,
          child: FilledButton(
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
              textStyle: Theme.of(c).textTheme.labelLarge
                  ?.copyWith(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            onPressed: () => choose(true),
            child: const Text('バックアップする', textAlign: TextAlign.center),
          ),
        ),
      ],
    ),
  ],
);

Future<bool> confirmBackup(
  BuildContext context,
  String title,
  String message,
  String yes,
  String no,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(message)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(no)),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(yes),
          ),
        ],
      ),
    ) ??
    false;

Future<bool> _confirmDisable(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        title: const Text('パスワード保護を解除'),
        content: const Text('オフにしますか？\n次から暗号化せずに保存します\nファイルを入手した人が日記を読めてしまいます'),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        actions: [
          Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed: () => Navigator.pop(c, false),
                  child: const Text('キャンセル', textAlign: TextAlign.center),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 10,
                    ),
                  ),
                  onPressed: () => Navigator.pop(c, true),
                  child: const Text('保護をオフにする', textAlign: TextAlign.center),
                ),
              ),
            ],
          ),
        ],
      ),
    ) ??
    false;

enum BackupStart { save, restore }

/// Names at most three differing days; a long list would hide the buttons.
String conflictDays(Set<String> dates) {
  final days = dates.toList()..sort();
  final shown = days.reversed
      .take(3)
      .map((d) {
        final day = DateTime.parse(d);
        return '${day.year}年${day.month}月${day.day}日';
      })
      .join('\n');
  return days.length > 3 ? '$shown\nほか${days.length - 3}件' : shown;
}

class BackupPage extends StatefulWidget {
  const BackupPage({
    super.key,
    required this.store,
    required this.onRestore,
    this.onStartFresh,
    this.onSaved,
    this.start,
    this.damaged,
  });
  final DiaryStore store;
  final VoidCallback onRestore;
  final VoidCallback? onStartFresh;
  final VoidCallback? onSaved;
  final BackupStart? start;
  final ({int revision, String hash})? damaged;
  @override
  State<BackupPage> createState() => BackupPageState();
}

class BackupPageState extends State<BackupPage> with WidgetsBindingObserver {
  final _scroll = ScrollController();
  final _closed = Completer<void>();
  bool get blocked => busy || settingsBusy || _launchPending;
  late bool _launchPending = widget.start != null;
  BackupPolicy? policy;
  bool _lastProtection = true;
  bool _attemptedAuto = false;
  bool settingsBusy = false;
  String? revealed;
  Timer? hideTimer;
  bool active = true;
  int _revealEpoch = 0;
  Completer<void>? _resume;
  void _wake() {
    _resume?.complete();
    _resume = null;
  }

  void _invalidateReveal() {
    _revealEpoch++;
    _wake();
    _hide();
    unawaited(_notifyNative('cancelReveal'));
  }

  void _hide() {
    hideTimer?.cancel();
    revealed = null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.isCurrentOf(context) == false) _invalidateReveal();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    active = state == AppLifecycleState.resumed;
    if (active) {
      _wake();
    } else if (mounted) {
      // Face ID deactivates the scene while the system prompt is up.
      // Actual backgrounding invalidates even a successful late callback.
      setState(
        state == AppLifecycleState.inactive || Platform.isAndroid
            ? _hide
            : _invalidateReveal,
      );
    }
  }

  Future<void> _notifyNative(String method, [Object? value]) async {
    try {
      await backupChannel.invokeMethod<void>(method, value);
    } catch (_) {}
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _invalidateReveal();
    _closed.complete();
    _scroll.dispose();
    backupChannel.setMethodCallHandler(null);
    unawaited(_notifyNative('secureWindow', false));
    super.dispose();
  }

  Future<void> _load() async {
    try {
      policy = await Future.any<BackupPolicy?>([
        service.policy(),
        _closed.future.then((_) => null),
      ]).timeout(const Duration(seconds: 8));
    } catch (_) {
      saveFailed = false;
      _lastProtection = policy?.protected ?? _lastProtection;
      policy = null;
      message = '保護設定を確認できません\n端末のロックを解除して再確認してください';
    }
    if (mounted) setState(() {});
  }

  Future<void> _showSecret() async {
    if (settingsBusy || busy) return;
    if (revealed != null) {
      setState(_hide);
      return;
    }
    setState(() {
      settingsBusy = true;
      saveFailed = false;
      message = null;
    });
    final epoch = ++_revealEpoch;
    final route = ModalRoute.of(context);
    bool valid() =>
        mounted && epoch == _revealEpoch && route?.isCurrent == true;
    try {
      final value = await BannerScope.system(
        context,
        () async => valid() && active
            ? await backupChannel.invokeMethod<String>('reveal')
            : null,
      );
      if (value == null || !valid()) return;
      if (!active) {
        final resumed = _resume = Completer<void>();
        await resumed.future.timeout(const Duration(seconds: 20));
      }
      if (!valid() || !active) return;
      await WidgetsBinding.instance.endOfFrame;
      if (!valid() || !active) return;
      setState(() => revealed = value);
      hideTimer = Timer(const Duration(seconds: 20), () {
        if (mounted) setState(_hide);
      });
    } on PlatformException catch (error) {
      message = error.code == 'lock'
          ? '表示には端末の画面ロックが必要です'
          : '本人確認ができなかったため表示できません';
    } catch (_) {
      message = 'パスワードを表示できませんでした';
    } finally {
      _resume = null;
      if (mounted) setState(() => settingsBusy = false);
    }
  }

  Future<bool> _setPassword() async {
    final secret = await _password(context, true);
    if (!mounted || secret == null) return false;
    final next = await service.policy('setPassword', secret);
    if (!next.protected || !next.saved) throw PasswordUnavailable();
    policy = next;
    return true;
  }

  Future<void> _configure({bool? enable}) async {
    if (busy || settingsBusy) return;
    setState(() {
      _hide();
      settingsBusy = true;
      saveFailed = false;
      message = null;
    });
    try {
      if (enable == null) {
        if (policy?.saved == true &&
            !await confirmBackup(
              context,
              'パスワードを変更しますか？',
              '変更前のファイルには元のパスワードが必要です\n元のパスワードを控えてから変更してください',
              '変更する',
              'キャンセル',
            )) {
          return;
        }
        if (!mounted) return;
        if (await _setPassword()) message = 'パスワードを保存しました';
      } else {
        if (!enable && !await _confirmDisable(context)) {
          return;
        }
        if (!mounted) return;
        // Both native vaults persist protection and the new password together.
        // Until that succeeds the original OFF policy survives every dismissal.
        if (enable && policy?.saved == false) {
          await _setPassword();
        } else {
          policy = await service.policy('setProtection', enable);
        }
      }
    } catch (_) {
      _lastProtection = policy?.protected ?? _lastProtection;
      policy = null;
      message = '保護設定を保存できませんでした\n再確認してください';
    } finally {
      if (mounted) setState(() => settingsBusy = false);
    }
  }

  late final service = BackupService(widget.store);
  bool busy = false, cancelled = false, restoring = false;
  bool saveFailed = false;
  String? message;
  String stage = '';
  int step = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    backupChannel.setMethodCallHandler((call) async {
      if (call.method == 'hideSecret' && mounted) setState(_invalidateReveal);
    });
    unawaited(_notifyNative('secureWindow', true));
    if (widget.onStartFresh != null && widget.start == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await _load();
      if (!mounted) return;
      setState(() => _launchPending = false);
      if (widget.start == BackupStart.restore) unawaited(_run(null));
    });
  }

  void progress(int n, String text) {
    if (!mounted || cancelled) throw BackupCancelled();
    if (mounted) {
      setState(() {
        stage = text;
        step = n;
      });
    }
  }

  int _attempt = 0;
  Completer<void>? _stopRead;
  Future<T> _read<T>(Future<T> operation) async {
    final stop = _stopRead = Completer<void>();
    try {
      return await Future.any<T>([
        operation,
        stop.future.then<T>((_) => throw BackupCancelled()),
      ]).timeout(const Duration(minutes: 1));
    } on BackupCancelled {
      unawaited(_notifyNative('cancelRead'));
      rethrow;
    } on TimeoutException {
      unawaited(_notifyNative('cancelRead'));
      rethrow;
    } finally {
      _stopRead = null;
    }
  }

  void _cancelOperation() => setState(() {
    cancelled = true;
    _stopRead?.complete();
  });

  Future<void> _run(BackupMode? mode) async {
    if (busy || settingsBusy) return;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _hide();
      busy = true;
      cancelled = false;
      message = null;
      step = 0;
      restoring = mode == null;
      saveFailed = false;
      stage = mode == null ? 'ファイルを選択してください' : '準備しています';
    });
    try {
      if (mode != null) {
        final current = await service.policy().timeout(
          const Duration(seconds: 8),
        );
        if (!mounted) return;
        policy = current;
        if (current.protected && !current.saved && !await _setPassword()) {
          return;
        }
        if (!mounted) return;
        final name = await BannerScope.system(
          context,
          () => service.save(mode, progress),
        );
        if (!mounted) return;
        widget.onSaved?.call();
        message = 'バックアップが完了しました\n$name';
      } else {
        final bytes = await BannerScope.system(
          context,
          () => _read(service.pick()),
        );
        if (!mounted || bytes == null) return;
        final base = widget.damaged == null ? null : DiaryState();
        Future<RestorePlan> inspect(String? password) {
          // A cancelled read must never advance a later attempt's UI.
          final generation = ++_attempt;
          return _read(
            service.inspect(bytes, password, (n, label) {
              if (generation != _attempt || !busy) throw BackupCancelled();
              progress(n, label);
            }, base: base),
          );
        }

        RestorePlan? plan;
        if (!encryptedBackup(bytes)) {
          plan = await inspect(null);
        } else {
          if (policy?.saved == true) {
            try {
              plan = await inspect(null);
            } on PlatformException {
              /* An older file may use a different password. */
            }
          }
          if (plan == null) {
            if (!mounted || cancelled) return;
            final password = await _password(context, false);
            if (password == null || !mounted) return;
            plan = await inspect(password);
          }
        }
        if (!mounted) return;
        if (cancelled) throw BackupCancelled();
        final restoreSettings = await _preview(plan);
        if (!mounted || restoreSettings == null) return;
        plan.keepCurrent = true;
        progress(5, 'まとめて復元しています');
        if (widget.damaged != null) {
          await widget.store.recoverDamaged(
            widget.damaged!,
            plan,
            preferences: restoreSettings,
          );
        } else {
          await widget.store.restoreBackup(plan, preferences: restoreSettings);
        }
        if (!mounted) return;
        widget.onRestore();
        message = [
          '復元が完了しました',
          '日記${plan.additions.length}件を追加しました',
          if (plan.conflicts.isNotEmpty)
            '内容が違う${plan.conflicts.length}件は\nこの端末の日記を残しました',
        ].join('\n');
      }
    } on BackupCancelled {
      if (cancelled) {
        message = restoring
            ? '読み込みを中断しました\nもう一度ファイルを選べます'
            : '処理を中断しました\n保存中のファイルが残ることがあります';
      }
      return;
    } on PasswordUnavailable {
      saveFailed = mode != null;
      message = 'パスワードの設定を確認してください\n保護なしでは保存しません';
    } on BackupTooLarge {
      saveFailed = mode != null;
      message = '容量の上限（32 MB）を超えています\n保存していません';
    } on BackupChanged {
      saveFailed = mode != null;
      message = '途中でデータが変わりました\n最新の内容でもう一度保存してください';
    } on StateError {
      saveFailed = mode != null;
      message = mode == null
          ? 'データが更新されました\n内容を確認し直してください'
          : backupFailureMessage(mode);
    } catch (e) {
      saveFailed = mode != null;
      message = mode == null
          ? e is TimeoutException
                ? '読み込みに時間がかかっています\nもう一度ファイルを選んでください'
                : '復元を確認できませんでした\nファイルとパスワードと空き容量を確認してください'
          : backupFailureMessage(
              mode,
              e is PlatformException
                  ? e.code
                  : e is TimeoutException
                  ? 'timeout'
                  : null,
            );
    } finally {
      _attempt++;
      if (mounted) {
        setState(() => busy = false);
        if (message != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
          });
        }
      }
    }
  }

  Future<bool?> _preview(RestorePlan plan) {
    bool prefs = plan.base.entries.isEmpty;
    return showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, update) => AlertDialog(
          title: const Text('復元内容の確認'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '追加する日記 ${plan.additions.length}件\n同じ内容のため除外 ${plan.duplicates}件',
                ),
                if (plan.conflicts.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    '内容が違う日記 ${plan.conflicts.length}件\n${conflictDays(plan.conflicts)}\nこの端末の日記を残します',
                  ),
                  const SizedBox(height: 12),
                ],
                if (widget.damaged != null)
                  const Text('元のデータを保全して新しい日記を作成します\nバックアップにない記録は表示されません')
                else
                  const Text('現在の日記は残ります\n購入や広告の利用権は変更しません'),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: prefs,
                  onChanged: (v) => update(() => prefs = v == true),
                  title: const Text('設定も復元する'),
                  subtitle: const Text(
                    '配色・入力方法・キャラクター・通知時刻を保存時の設定に変更します\n登録した言葉はこの端末に追加します\n通知のオン／オフは変わりません',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('キャンセル'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                textStyle: Theme.of(c).textTheme.labelLarge
                    ?.copyWith(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              onPressed:
                  ((!prefs || widget.damaged != null) && plan.additions.isEmpty)
                  ? null
                  : () => Navigator.pop(c, prefs),
              child: const Text('復元する'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _disable() async {
    if (busy ||
        !await confirmBackup(
          context,
          '自動バックアップをオフにしますか？',
          '保存済みのファイルは残ります',
          'オフにする',
          'キャンセル',
        ) ||
        !mounted) {
      return;
    }
    setState(() {
      busy = true;
      cancelled = false;
      message = null;
      step = 0;
      saveFailed = false;
      stage = '設定を保存しています';
    });
    try {
      await widget.store.disableBackup();
    } catch (_) {
      message = '設定を保存できませんでした';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fresh = widget.onStartFresh;
    if (fresh != null && widget.start == BackupStart.save) {
      final notice = policy == null
          ? '保存前に保護設定を再確認します'
          : policy!.protected
          ? ''
          : 'パスワード保護はオフです\nファイルを持つ人が内容を読めます';
      void choose(bool save) {
        if (blocked || !active) return;
        if (!save) return fresh();
        _attemptedAuto = true;
        unawaited(_run(BackupMode.automatic));
      }

      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && !blocked) fresh();
        },
        child: SafeArea(
          child: _launchPending
              ? const Center(child: CircularProgressIndicator())
              : !_attemptedAuto
              ? automaticBackupDialog(
                  context,
                  estimate(widget.store.state),
                  notice,
                  choose,
                )
              : AlertDialog(
                  title: const Text('自動バックアップ', textAlign: TextAlign.center),
                  content: SingleChildScrollView(
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        busy
                            ? stage
                            : saveFailed
                            ? 'バックアップに失敗しました\n$message'
                            : message ?? '保存を中止しました',
                      ),
                    ),
                  ),
                  actions: [
                    if (!busy)
                      TextButton(onPressed: fresh, child: const Text('ホームへ')),
                    if (!busy && saveFailed)
                      FilledButton(
                        onPressed: () => choose(true),
                        child: const Text('再試行'),
                      ),
                  ],
                ),
        ),
      );
    }
    if (fresh != null) {
      return PopScope(
        canPop: false,
        child: SafeArea(
          child: busy
              ? AlertDialog(
                  content: Semantics(liveRegion: true, child: Text(stage)),
                  actions: [
                    if (step < 5)
                      TextButton(
                        onPressed: cancelled ? null : _cancelOperation,
                        child: Text(cancelled ? '中断しています' : '中断する'),
                      ),
                  ],
                )
              : _initialChoice(context, fresh, () => _run(null), message),
        ),
      );
    }
    final state = widget.damaged == null ? widget.store.state : DiaryState(),
        local = localBackup(state);
    final enabled = local['folder'] is String;
    final date = DateTime.tryParse(local['last']?.toString() ?? '')?.toLocal();
    return PopScope(
      canPop: !blocked,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('バックアップ'),
          automaticallyImplyLeading: !blocked,
          bottom: const SettingsDivider(key: ValueKey('backup-title-divider')),
        ),
        body: SafeArea(
          child: ListView(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 36),
            children: [
              if (busy) ...[
                const SizedBox(height: 24),
                LinearProgressIndicator(value: step / 6),
                const SizedBox(height: 16),
                Semantics(
                  liveRegion: true,
                  child: Text(stage, textAlign: TextAlign.center),
                ),
                if ((restoring && step < 5) ||
                    (!restoring && step > 0 && step < 4))
                  TextButton(
                    onPressed: cancelled ? null : _cancelOperation,
                    child: Text(cancelled ? '中断しています' : '中断する'),
                  ),
              ] else ...[
                if (message != null)
                  Card(
                    color: saveFailed
                        ? Theme.of(context).colorScheme.errorContainer
                        : null,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          saveFailed ? 'バックアップに失敗しました\n$message' : message!,
                          style: saveFailed
                              ? TextStyle(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onErrorContainer,
                                )
                              : null,
                        ),
                      ),
                    ),
                  ),
                if (widget.damaged != null)
                  const Text(
                    '元のデータは残ります\n選んだバックアップから新しい日記を作成します\n保存後の変更は反映されません',
                  )
                else ...[
                  if (local['transaction'] != null)
                    const FitText('保存先を確認中です\n次の保存時にも確認します')
                  else if (local['policyPending'] == true ||
                      local['autoPolicyPending'] == true && enabled)
                    const FitText(
                      '保護設定の変更がバックアップに反映されていません\n再保存するまで以前の設定が適用されます',
                    ),
                  if (date == null)
                    const ColoredBox(
                      color: Color(0xfffff3bd),
                      child: Padding(
                        padding: EdgeInsets.all(12),
                        child: Row(
                          children: [
                            Icon(
                              Icons.warning_rounded,
                              color: Color(0xffab7200),
                            ),
                            SizedBox(width: 8),
                            Expanded(
                              child: FitText(
                                'まだバックアップしていません',
                                style: TextStyle(
                                  color: Color(0xff543900),
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    Text(
                      '最終保存　${date.toString().substring(0, 16)}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: () => _run(BackupMode.manual),
                    icon: const Icon(Icons.save_outlined),
                    label: const FitText('手動バックアップ'),
                  ),
                  const FitText('手動と自動で同じフォルダを選ぶと\nおしゃべり日記.oshaberi を更新します'),
                  const SizedBox(height: 12),
                  SwitchListTile(
                    key: const ValueKey('backup-protected'),
                    contentPadding: EdgeInsets.zero,
                    value: policy?.protected ?? _lastProtection,
                    title: const FitText('パスワード保護'),
                    subtitle: policy == null
                        ? const FitText('設定を確認してください')
                        : policy!.protected
                        ? const FitText('暗号化して保存します')
                        : null,
                    onChanged: settingsBusy || policy == null
                        ? null
                        : (v) => _configure(enable: v),
                  ),
                  if (policy == null)
                    TextButton(onPressed: _load, child: const Text('再確認')),
                  if (policy?.saved == true)
                    Row(
                      children: [
                        Expanded(
                          child: revealed == null
                              ? const Text('保存済み　••••••••')
                              : ExcludeSemantics(
                                  child: Text(revealed!, softWrap: true),
                                ),
                        ),
                        IconButton(
                          tooltip: revealed == null ? '本人確認して表示' : 'パスワードを隠す',
                          onPressed: settingsBusy ? null : _showSecret,
                          icon: Icon(
                            revealed == null
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                        ),
                      ],
                    ),
                  if (policy?.protected == true)
                    TextButton(
                      key: ValueKey(
                        policy!.saved
                            ? 'backup-change-password'
                            : 'backup-set-password',
                      ),
                      style: TextButton.styleFrom(
                        textStyle: Theme.of(context).textTheme.labelLarge
                            ?.copyWith(
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                            ),
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: settingsBusy ? null : () => _configure(),
                      child: Text(
                        policy?.saved == true ? 'パスワードを変更' : 'パスワードを設定',
                      ),
                    ),
                  if (policy != null)
                    _BackupWarning(protected: policy!.protected),
                  const Divider(height: 32),
                  SwitchListTile(
                    key: const ValueKey('backup-auto'),
                    contentPadding: EdgeInsets.zero,
                    value: enabled,
                    onChanged: (v) => v ? _run(BackupMode.setup) : _disable(),
                    title: const FitText('自動バックアップ'),
                    subtitle: const FitText('最初に保存先を選び\n変更後の起動時に確認して更新します'),
                  ),
                  if (enabled) ...[
                    OutlinedButton(
                      onPressed: () => _run(BackupMode.automatic),
                      child: const FitText('今すぐバックアップ'),
                    ),
                    TextButton(
                      onPressed: () => _run(BackupMode.setup),
                      child: const FitText('保存先を選び直す'),
                    ),
                  ],
                  const Divider(height: 32),
                ],
                OutlinedButton.icon(
                  onPressed: () => _run(null),
                  icon: const Icon(Icons.folder_open),
                  label: const FitText('バックアップから復元'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
