import '../core/date_utils.dart';
import '../models/models.dart';

/// 以 anchor 为基准，计算第 step 次发生的日期时间（step 从 0 开始）。
DateTime occurrenceAt(
  DateTime anchor,
  Frequency frequency,
  int interval,
  int step,
) {
  final n = interval <= 0 ? 1 : interval;
  switch (frequency) {
    case Frequency.daily:
      return anchor.add(Duration(days: n * step));
    case Frequency.weekly:
      return anchor.add(Duration(days: 7 * n * step));
    case Frequency.monthly:
      return addMonthsClamped(anchor, n * step);
    case Frequency.yearly:
      return addYearsClamped(anchor, n * step);
  }
}

/// 严格晚于 after 的下一次发生时间。
DateTime nextOccurrenceAfter(
  DateTime anchor,
  Frequency frequency,
  int interval,
  DateTime after,
) {
  // 估算 step 起点，避免从 0 开始的大量循环
  final delta = after.difference(anchor);
  int approx;
  switch (frequency) {
    case Frequency.daily:
      approx = delta.inDays ~/ (interval <= 0 ? 1 : interval);
    case Frequency.weekly:
      approx = delta.inDays ~/ (7 * (interval <= 0 ? 1 : interval));
    case Frequency.monthly:
      approx = (delta.inDays / 30.0).floor() ~/ (interval <= 0 ? 1 : interval);
    case Frequency.yearly:
      approx = (delta.inDays / 365.0).floor() ~/ (interval <= 0 ? 1 : interval);
  }
  var step = approx > 1 ? approx - 1 : 0;
  var guard = 0;
  var value = occurrenceAt(anchor, frequency, interval, step);
  while (!value.isAfter(after) && guard < 100000) {
    step++;
    value = occurrenceAt(anchor, frequency, interval, step);
    guard++;
  }
  return value;
}
