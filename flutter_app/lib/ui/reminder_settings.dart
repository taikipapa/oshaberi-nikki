import 'package:material_ui/material_ui.dart';

import '../data/diary_store.dart';
import '../services/banner_guard.dart';
import '../services/diary_prompts.dart';

class ReminderSettings extends StatefulWidget {
  const ReminderSettings({super.key, required this.store, required this.clock});
  final DiaryStore store;
  final DateTime Function() clock;
  @override
  State<ReminderSettings> createState() => _ReminderSettingsState();
}

class _ReminderSettingsState extends State<ReminderSettings>
    with WidgetsBindingObserver {
  bool busy = false;
  String? message;
  static const denied = '通知が許可されていません。端末の設定で通知を許可してください。';
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    if (busy || !reminderEnabled(widget.store.state.settings)) return;
    try {
      final ok = await promptChannel.invokeMethod<bool>('authorized');
      if (mounted && !busy) {
        setState(() => message = ok == true ? null : denied);
      }
    } catch (_) {
      if (mounted) setState(() => message = '通知の許可を確認できませんでした');
    }
  }

  Future<void> _change({bool? enabled, int? minute}) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = null;
    });
    final store = widget.store;
    final clock = widget.clock;
    try {
      if (enabled == true &&
          await BannerScope.system(
                context,
                () => promptChannel.invokeMethod<bool>('authorize'),
              ) !=
              true) {
        message = denied;
        return;
      }
      if (!mounted) return;
      await store.updateSettings(
        (_) => {'dailyReminder': ?enabled, 'reminderMinute': ?minute},
      );
      final ok = await syncReminder(store.state, clock());
      if (!ok) message = '通知を更新できませんでした。端末の通知設定をご確認ください。';
    } catch (_) {
      message = '設定を保存できませんでした。もう一度お試しください。';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = widget.store.state.settings;
    final minute = reminderMinute(settings);
    final time = TimeOfDay(hour: minute ~/ 60, minute: minute % 60);
    final enabled = reminderEnabled(settings);
    final editable = enabled && !busy && message != denied;
    final picker = _clock(time, enabled);
    return Scaffold(
      appBar: AppBar(title: const Text('通知設定')),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.notifications_outlined,
                        key: ValueKey('bell'),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          '日記の通知',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      Semantics(
                        label: '日記の通知',
                        child: Switch(
                          key: const ValueKey('daily-reminder'),
                          value: enabled,
                          onChanged: busy ? null : (v) => _change(enabled: v),
                        ),
                      ),
                    ],
                  ),
                  const FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '今日の日記をまだ書いていないときに\nキャラクターがお知らせします',
                      style: TextStyle(height: 1.45),
                    ),
                  ),
                  if (message != null)
                    Text(
                      message!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: Semantics(
                label: editable ? null : '通知時刻 ${time.format(context)}',
                enabled: editable,
                child: ExcludeSemantics(
                  excluding: !editable,
                  child: ExcludeFocus(
                    excluding: !editable,
                    child: IgnorePointer(
                      ignoring: !editable,
                      child: Opacity(opacity: enabled ? 1 : .46, child: picker),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Retain the stock Material clock's portrait geometry. Only the area above
  // the fixed footer participates in fitting the dial.
  Widget _clock(TimeOfDay time, bool enabled) {
    const size = Size(392, 568);
    final media = MediaQuery.of(context).copyWith(
      size: size,
      padding: EdgeInsets.zero,
      viewPadding: EdgeInsets.zero,
      viewInsets: EdgeInsets.zero,
      textScaler: TextScaler.noScaling,
    );
    return FittedBox(
      fit: BoxFit.contain,
      child: SizedBox.fromSize(
        size: size,
        child: MediaQuery(
          data: media,
          child: Navigator(
            key: ValueKey((enabled, time, _reset)),
            onGenerateRoute: (_) => _ClockRoute(time, _finishClock),
          ),
        ),
      ),
    );
  }

  void _finishClock(TimeOfDay? selected) {
    if (!mounted ||
        !reminderEnabled(widget.store.state.settings) ||
        busy ||
        message == denied) {
      return;
    }
    setState(() => _reset++);
    if (selected != null) {
      _change(minute: selected.hour * 60 + selected.minute);
    }
  }

  int _reset = 0;
}

// The stock picker sends OK and Cancel to its nearest Navigator. Consume those
// results here so the settings route and its fixed footer stay in place.
class _ClockRoute extends PageRouteBuilder<TimeOfDay> {
  _ClockRoute(TimeOfDay time, this.finish)
    : super(
        transitionDuration: Duration.zero,
        pageBuilder: (_, _, _) => TimePickerDialog(
          key: const ValueKey('reminder-time'),
          initialTime: time,
          helpText: '通知時刻',
          orientation: Orientation.portrait,
        ),
      );
  final ValueChanged<TimeOfDay?> finish;
  @override
  bool didPop(TimeOfDay? result) {
    addLocalHistoryEntry(LocalHistoryEntry(onRemove: () => finish(result)));
    return super.didPop(result);
  }
}
