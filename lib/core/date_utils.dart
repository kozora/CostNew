import 'package:intl/intl.dart';

/// 解析 URL Scheme / 导入模板中常见的日期格式
DateTime? parseFlexibleDate(String? input, {DateTime? now}) {
  if (input == null) return null;
  final s = input.trim();
  if (s.isEmpty) return null;
  final n = now ?? DateTime.now();
  // 仅日期：yyyy.MM.dd / yyyy-MM-dd / yyyy/MM/dd / yyyy年MM月dd日
  final m = RegExp(
    r'^(\d{4})[.\-/年](\d{1,2})[.\-/月](\d{1,2})日?(?:\s+(\d{1,2}):(\d{1,2})(?::(\d{1,2}))?)?$',
  ).firstMatch(s);
  if (m != null) {
    final y = int.parse(m.group(1)!);
    final mo = int.parse(m.group(2)!);
    final d = int.parse(m.group(3)!);
    final h = int.tryParse(m.group(4) ?? '') ?? 0;
    final mi = int.tryParse(m.group(5) ?? '') ?? 0;
    final se = int.tryParse(m.group(6) ?? '') ?? 0;
    if (mo < 1 || mo > 12 || d < 1 || d > 31 || h > 23 || mi > 59) return null;
    final dt = DateTime(y, mo, d, h, mi, se);
    if (dt.year != y || dt.month != mo || dt.day != d) return null;
    return dt;
  }
  // 中文相对日期
  if (s == '今天' || s == '今日') return DateTime(n.year, n.month, n.day);
  if (s == '昨天' || s == '昨日') {
    final d = DateTime(
      n.year,
      n.month,
      n.day,
    ).subtract(const Duration(days: 1));
    return d;
  }
  if (s == '前天') {
    final d = DateTime(
      n.year,
      n.month,
      n.day,
    ).subtract(const Duration(days: 2));
    return d;
  }
  // 月日（无年份）
  final md = RegExp(r'^(\d{1,2})月(\d{1,2})日(?:\s+(\d{1,2}):(\d{1,2}))?$')
      .firstMatch(s);
  if (md != null) {
    final mo = int.parse(md.group(1)!);
    final d = int.parse(md.group(2)!);
    final h = int.tryParse(md.group(3) ?? '') ?? 0;
    final mi = int.tryParse(md.group(4) ?? '') ?? 0;
    return DateTime(n.year, mo, d, h, mi);
  }
  // 尝试 DateTime.parse（ISO）
  try {
    return DateTime.parse(s.replaceFirst(' ', 'T'));
  } catch (_) {
    return null;
  }
}

/// 解析 HH:mm
({int hour, int minute})? parseHourMinute(String? input) {
  if (input == null) return null;
  final m = RegExp(r'^(\d{1,2}):(\d{1,2})$').firstMatch(input.trim());
  if (m == null) return null;
  final h = int.parse(m.group(1)!);
  final mi = int.parse(m.group(2)!);
  if (h > 23 || mi > 59) return null;
  return (hour: h, minute: mi);
}

String formatDate(DateTime dt) => DateFormat('yyyy-MM-dd').format(dt);
String formatDateTime(DateTime dt) => DateFormat('yyyy-MM-dd HH:mm').format(dt);
String formatTime(DateTime dt) => DateFormat('HH:mm').format(dt);
String formatDateUrl(DateTime dt) => DateFormat('yyyy.MM.dd').format(dt);
String formatTimeUrl(DateTime dt) => DateFormat('HH:mm').format(dt);
String formatMonth(DateTime dt) => DateFormat('yyyy年MM月').format(dt);
String formatDayHeader(DateTime dt) {
  const weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
  return '${dt.month}月${dt.day.toString().padLeft(2, '0')}日 ${weekdays[dt.weekday - 1]}';
}

String relativeDayLabel(DateTime dt, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  final d = DateTime(dt.year, dt.month, dt.day);
  final diff = today.difference(d).inDays;
  if (diff == 0) return '今天';
  if (diff == 1) return '昨天';
  if (diff == -1) return '明天';
  return formatDate(dt);
}

DateTime startOfDay(DateTime dt) => DateTime(dt.year, dt.month, dt.day);
DateTime endOfDay(DateTime dt) =>
    DateTime(dt.year, dt.month, dt.day, 23, 59, 59, 999);

DateTime startOfMonth(DateTime dt) => DateTime(dt.year, dt.month, 1);
DateTime endOfMonth(DateTime dt) =>
    DateTime(dt.year, dt.month + 1, 0, 23, 59, 59, 999);
DateTime startOfWeek(DateTime dt) {
  final s = startOfDay(dt);
  return s.subtract(Duration(days: (s.weekday + 6) % 7)); // 周一
}

DateTime endOfWeek(DateTime dt) => startOfWeek(dt).add(
  const Duration(
    days: 6,
    hours: 23,
    minutes: 59,
    seconds: 59,
    milliseconds: 999,
  ),
);

DateTime addMonthsClamped(DateTime dt, int months) {
  final y = dt.year + (dt.month - 1 + months) ~/ 12;
  final m = (dt.month - 1 + months) % 12 + 1;
  final lastDay = DateTime(y, m + 1, 0).day;
  final day = dt.day > lastDay ? lastDay : dt.day;
  return DateTime(y, m, day, dt.hour, dt.minute, dt.second, dt.millisecond);
}

DateTime addYearsClamped(DateTime dt, int years) {
  final lastDay = DateTime(dt.year + years, dt.month + 1, 0).day;
  final day = dt.day > lastDay ? lastDay : dt.day;
  return DateTime(
    dt.year + years,
    dt.month,
    day,
    dt.hour,
    dt.minute,
    dt.second,
  );
}

class MonthRange {
  final DateTime start;
  final DateTime end;
  const MonthRange(this.start, this.end);
}

MonthRange monthRange(DateTime dt) =>
    MonthRange(startOfMonth(dt), endOfMonth(dt));
