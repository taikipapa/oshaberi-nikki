import 'dart:collection';
import 'dart:math' as math;

// Phones report room and microphone noise well above zero, at a level that
// differs by place and model. Follow the quietest recent samples as the floor
// so silence stays a dot and only sound clearly above it becomes a bar.
class VoiceNoiseGate {
  static const window = 60, warmup = 3, margin = .16, ceiling = .6;
  final _recent = ListQueue<double>();

  double apply(double level) {
    if (_recent.length == window) _recent.removeFirst();
    _recent.add(level);
    // The microphone can pop while it opens.
    if (_recent.length <= warmup) return 0;
    final sorted = _recent.toList()..sort();
    // A cap keeps long unbroken speech from being learned as noise.
    final start = math.min(sorted[(sorted.length - 1) ~/ 10], ceiling) + margin;
    return math.max(0, (level - start) / (1 - start));
  }
}
