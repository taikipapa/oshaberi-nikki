import 'dart:math' as math;

import 'settings_divider.dart';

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
  static const denied = '通知が許可されていません\n端末の設定で通知を許可してください';
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
    final pending = _writes[widget.store];
    pending?.whenComplete(() {
      if (mounted) setState(() {});
    });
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

  int? _chosen;
  int _sequence = 0;
  static final _writes = Expando<Future<void>>();
  Future<void> _change({bool? enabled, int? minute}) async {
    if (busy) return;
    final id = ++_sequence;
    final store = widget.store;
    final clock = widget.clock;
    setState(() {
      busy = enabled != null;
      if (minute != null) _chosen = minute;
      message = null;
    });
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
      if (enabled == true && !mounted) return;
      // Queue across route lifetimes. The last confirmed edit must survive Back.
      final previous = _writes[store];
      final operation = () async {
        await previous;
        final before = store.state.settings;
        if (minute != null && !reminderEnabled(before)) return;
        try {
          await store.updateSettings(
            (_) => {'dailyReminder': ?enabled, 'reminderMinute': ?minute},
          );
          if (!await syncReminder(store.state, clock())) {
            if (enabled != false) {
              await store.updateSettings(
                (_) => {
                  'dailyReminder': reminderEnabled(before),
                  'reminderMinute': reminderMinute(before),
                },
              );
            }
            await syncReminder(store.state, clock());
            if (id == _sequence) message = '通知を更新できませんでした\n端末の通知設定をご確認ください';
          }
        } catch (_) {
          await syncReminder(store.state, clock());
          if (id == _sequence) message = '設定を保存できませんでした\nもう一度お試しください';
        }
      }();
      _writes[store] = operation;
      await operation;
    } catch (_) {
      if (id == _sequence) message = '通知の許可を確認できませんでした';
    } finally {
      if (mounted && id == _sequence) {
        setState(() {
          busy = false;
          _chosen = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = widget.store.state.settings;
    final minute = _chosen ?? reminderMinute(settings);
    final time = TimeOfDay(hour: minute ~/ 60, minute: minute % 60);
    final enabled = reminderEnabled(settings);
    final editable = enabled && !busy && message != denied;
    final picker = _ReminderClock(
      key: ValueKey(enabled),
      value: minute,
      onChange: (v) {
        if (editable) _change(minute: v);
      },
    );
    return Scaffold(
      appBar: AppBar(
        bottom: const SettingsDivider(),
        title: const Text('通知設定'),
      ),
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
}

class _ReminderClock extends StatefulWidget {
  const _ReminderClock({
    super.key,
    required this.value,
    required this.onChange,
  });
  final int value;
  final ValueChanged<int> onChange;
  @override
  State<_ReminderClock> createState() => _ReminderClockState();
}

class _ReminderClockState extends State<_ReminderClock> {
  bool hour = true;
  int? preview;
  int get value => preview ?? widget.value;
  int combine(int n) =>
      hour ? n * 60 + widget.value % 60 : widget.value ~/ 60 * 60 + n;
  void select(int n) {
    widget.onChange(combine(n));
    setState(() {
      preview = null;
      hour = false;
    });
  }

  int? at(Offset p) {
    final d = p - const Offset(150, 150);
    if (d.distance < 24 || d.distance > 155) return null;
    final steps = hour ? 12 : 60;
    final n = (math.atan2(d.dx, -d.dy) * steps / (2 * math.pi)).round() % steps;
    return hour
        ? (d.distance < 103
              ? (n == 0 ? 0 : n + 12)
              : n == 0
              ? 12
              : n)
        : n;
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final chosen = hour ? value ~/ 60 : value % 60;
    String number(int n) => n.toString().padLeft(2, '0');
    Widget digit(bool h) {
      final n = h ? value ~/ 60 : value % 60;
      final unit = h ? '時' : '分';
      void adjust(int amount) {
        final v = (n + amount) % (h ? 24 : 60);
        widget.onChange(h ? v * 60 + value % 60 : value ~/ 60 * 60 + v);
      }

      return Semantics(
        label: '$n$unit',
        selected: h == hour,
        button: true,
        onIncrease: () => adjust(1),
        onDecrease: () => adjust(-1),
        child: TextButton(
          key: ValueKey(h ? 'clock-hour' : 'clock-minute'),
          style: TextButton.styleFrom(
            backgroundColor: hour == h
                ? colors.primaryContainer
                : colors.surfaceContainerHighest,
            foregroundColor: hour == h
                ? colors.onPrimaryContainer
                : colors.onSurface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            fixedSize: const Size(105, 72),
          ),
          onPressed: () => setState(() => hour = h),
          child: ExcludeSemantics(
            child: Text(
              number(n),
              style: const TextStyle(fontSize: 44, height: 1.05),
            ),
          ),
        ),
      );
    }

    Offset point(int n) {
      final angle = n * math.pi / (hour ? 6 : 30);
      final radius = hour && (n == 0 || n > 12) ? 80.0 : 126.0;
      return Offset(math.sin(angle), -math.cos(angle)) * radius;
    }

    Widget tick(int n) {
      final offset = point(n);
      return Positioned(
        left: 129 + offset.dx,
        top: 129 + offset.dy,
        width: 42,
        height: 42,
        child: Semantics(
          button: true,
          selected: chosen == n,
          label: '$n${hour ? "時" : "分"}',
          onTap: () => select(n),
          child: ExcludeSemantics(
            child: Center(
              child: Text(
                hour && n != 0 ? '$n' : number(n),
                key: ValueKey('tick-$n'),
                style: TextStyle(
                  fontSize: 18,
                  color: chosen == n ? colors.onPrimary : colors.onSurface,
                ),
              ),
            ),
          ),
        ),
      );
    }

    final end = point(chosen);
    return Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: MediaQuery.withNoTextScaling(
          child: Container(
            key: const ValueKey('reminder-time'),
            margin: const EdgeInsets.symmetric(vertical: 8),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(26),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  '通知時刻',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    digit(true),
                    const Text(' : ', style: TextStyle(fontSize: 36)),
                    digit(false),
                  ],
                ),
                const SizedBox(height: 14),
                GestureDetector(
                  key: const ValueKey('reminder-dial'),
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  onTapUp: (e) {
                    final n = at(e.localPosition);
                    if (n != null) select(n);
                  },
                  onPanUpdate: (e) {
                    final n = at(e.localPosition);
                    if (n != null) setState(() => preview = combine(n));
                  },
                  onPanCancel: () => setState(() => preview = null),
                  onPanEnd: (_) {
                    if (preview != null) select(chosenValue());
                  },
                  child: Container(
                    width: 300,
                    height: 300,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: colors.surfaceContainerHighest,
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Transform.rotate(
                          angle: end.direction,
                          child: Transform.translate(
                            offset: Offset(end.distance / 2, 0),
                            child: Container(
                              width: end.distance,
                              height: 2,
                              color: colors.primary,
                            ),
                          ),
                        ),
                        CircleAvatar(
                          radius: 4,
                          backgroundColor: colors.primary,
                        ),
                        Positioned(
                          left: 130 + end.dx,
                          top: 130 + end.dy,
                          child: CircleAvatar(
                            radius: 20,
                            backgroundColor: colors.primary,
                            child: !hour && chosen % 5 != 0
                                ? CircleAvatar(
                                    radius: 3,
                                    backgroundColor: colors.onPrimary,
                                  )
                                : null,
                          ),
                        ),
                        for (int n = 0; n < (hour ? 24 : 60); n += hour ? 1 : 5)
                          tick(n),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  int chosenValue() => hour ? value ~/ 60 : value % 60;
}
