import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/date_utils.dart';
import '../../core/money.dart';
import '../../core/theme.dart';
import '../../state/app_state.dart';

/// 统计页：月份切换、当月收入/支出/结余、支出分类饼图、近 6 个月趋势、分类排行。
class StatsPage extends StatefulWidget {
  const StatsPage({super.key});

  @override
  State<StatsPage> createState() => _StatsPageState();
}

/// 当月结余（分）。
int statsBalanceCents(int income, int expense) => income - expense;

/// 占比（百分数，0-100）。总数 <= 0 时返回 0。
double statsPercent(int part, int total) =>
    total <= 0 ? 0.0 : part * 100.0 / total;

/// 把分类支出明细按金额降序排列，过滤掉 0 及以下。
List<MapEntry<String, int>> sortExpenseBreakdown(Map<String, int> breakdown) {
  final list = breakdown.entries.where((e) => e.value > 0).toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  return list;
}

/// 图表配色（2026-12 视觉升级）：低饱和现代色板，替代 Material 原色。
const List<int> _kCategoryPalette = [
  0xFF2A9D72, // emerald
  0xFF5B8DEF, // blue
  0xFFE8A33D, // amber
  0xFF9D6BF5, // violet
  0xFFE4577E, // rose
  0xFF2AA8A0, // teal
  0xFF8D6E63, // brown
  0xFFEF5DA8, // pink
  0xFF5C6BC0, // indigo
  0xFF009688, // green-teal
  0xFFF2C94C, // yellow
  0xFFFF7043, // coral
];

class _StatsPageState extends State<StatsPage> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month, 1);

  void _shiftMonth(int delta) {
    setState(() {
      _month = DateTime(_month.year, _month.month + delta, 1);
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final book = app.currentBook;
    final range = monthRange(_month);
    final summary = app.monthSummary(_month);
    final breakdown = app.categoryExpenseBreakdown(range.start, range.end);
    final entries = sortExpenseBreakdown(breakdown);
    final totalExpense = entries.fold<int>(0, (s, e) => s + e.value);
    final trend = app.monthlyTrend(6);

    return Scaffold(
      appBar: AppBar(title: const Text('统计')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          _buildMonthSwitcher(),
          const SizedBox(height: 12),
          _buildSummaryCard(summary, book.currency),
          const SizedBox(height: 16),
          _buildPieCard(app, entries, totalExpense, book.currency),
          const SizedBox(height: 16),
          _buildTrendCard(trend),
          const SizedBox(height: 16),
          _buildRankCard(app, entries, totalExpense, book.currency),
        ],
      ),
    );
  }

  Widget _buildMonthSwitcher() {
    return Row(
      children: [
        _arrowChip(Icons.chevron_left, () => _shiftMonth(-1)),
        Expanded(
          child: Center(
            child: Text(
              formatMonth(_month),
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        _arrowChip(Icons.chevron_right, () => _shiftMonth(1)),
        const SizedBox(width: 6),
        Material(
          color: Theme.of(context)
              .colorScheme
              .primary
              .withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(999),
          child: InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: () {
              final now = DateTime.now();
              setState(() => _month = DateTime(now.year, now.month, 1));
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Text(
                '本月',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _arrowChip(IconData icon, VoidCallback onTap) {
    return Material(
      color: Theme.of(context)
          .colorScheme
          .surfaceContainerHighest
          .withValues(alpha: 0.7),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 32,
          height: 32,
          child: Icon(icon, size: 18),
        ),
      ),
    );
  }

  Widget _buildSummaryCard(
    ({int income, int expense}) summary,
    String currency,
  ) {
    final balance = statsBalanceCents(summary.income, summary.expense);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Expanded(
              child: _summaryItem(
                '收入',
                formatMoney(summary.income, currency: currency),
                kIncomeColor,
              ),
            ),
            Expanded(
              child: _summaryItem(
                '支出',
                formatMoney(summary.expense, currency: currency),
                kExpenseColor,
              ),
            ),
            Expanded(
              child: _summaryItem(
                '结余',
                formatMoney(balance, currency: currency),
                balance < 0 ? kExpenseColor : kIncomeColor,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _summaryItem(String label, String value, Color color) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
      const SizedBox(height: 4),
      FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(
          value,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ),
    ],
  );

  Color _categoryColor(AppState app, String id, int index) {
    final cat = app.categoryById(id);
    if (cat != null) return Color(cat.color);
    return Color(_kCategoryPalette[index % _kCategoryPalette.length]);
  }

  String _categoryName(AppState app, String id) {
    if (id == 'uncategorized') return '未分类';
    return app.categoryById(id)?.name ?? '未分类';
  }

  Widget _buildPieCard(
    AppState app,
    List<MapEntry<String, int>> entries,
    int total,
    String currency,
  ) {
    if (entries.isEmpty || total <= 0) {
      return _emptyCard('本月暂无支出，无法生成分类饼图');
    }
    final sections = <PieChartSectionData>[];
    for (var i = 0; i < entries.length; i++) {
      final e = entries[i];
      final pct = statsPercent(e.value, total);
      sections.add(
        PieChartSectionData(
          value: e.value.toDouble(),
          color: _categoryColor(app, e.key, i),
          radius: 54,
          title: '${pct.toStringAsFixed(pct >= 10 ? 0 : 1)}%',
          titleStyle: const TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w600,
            color: Colors.white,
          ),
          showTitle: pct >= 4,
        ),
      );
    }
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '支出分类占比',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 220,
              child: PieChart(
                PieChartData(
                  sections: sections,
                  centerSpaceRadius: 42,
                  sectionsSpace: 2,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 6,
              children: [
                for (var i = 0; i < entries.length; i++)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: _categoryColor(app, entries[i].key, i),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '${_categoryName(app, entries[i].key)} ${statsPercent(entries[i].value, total).toStringAsFixed(1)}%',
                        style: const TextStyle(fontSize: 11),
                      ),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '合计 ${formatMoney(total, currency: currency)}',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTrendCard(
    List<({DateTime month, int income, int expense})> trend,
  ) {
    var maxValue = 0;
    for (final t in trend) {
      if (t.income > maxValue) maxValue = t.income;
      if (t.expense > maxValue) maxValue = t.expense;
    }
    final maxY = maxValue <= 0 ? 100.0 : maxValue * 1.2 / 100.0;
    final groups = <BarChartGroupData>[];
    for (var i = 0; i < trend.length; i++) {
      groups.add(
        BarChartGroupData(
          x: i,
          barsSpace: 4,
          barRods: [
            BarChartRodData(
              toY: trend[i].income / 100.0,
              color: kIncomeColor,
              width: 7,
              borderRadius: BorderRadius.circular(3),
            ),
            BarChartRodData(
              toY: trend[i].expense / 100.0,
              color: kExpenseColor,
              width: 7,
              borderRadius: BorderRadius.circular(3),
            ),
          ],
        ),
      );
    }

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '近 6 个月收支',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                _dot(kIncomeColor),
                const SizedBox(width: 4),
                const Text('收入', style: TextStyle(fontSize: 12)),
                const SizedBox(width: 14),
                _dot(kExpenseColor),
                const SizedBox(width: 4),
                const Text('支出', style: TextStyle(fontSize: 12)),
              ],
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 220,
              child: BarChart(
                BarChartData(
                  maxY: maxY,
                  minY: 0,
                  barGroups: groups,
                  gridData: const FlGridData(
                    show: true,
                    drawVerticalLine: false,
                  ),
                  borderData: FlBorderData(show: false),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(),
                    rightTitles: const AxisTitles(),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 44,
                        getTitlesWidget: (value, meta) => Text(
                          _compactYuan(value),
                          style: TextStyle(
                            fontSize: 10,
                            color: Colors.grey.shade600,
                          ),
                        ),
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 24,
                        interval: 1,
                        getTitlesWidget: (value, meta) {
                          final i = value.round();
                          if (i < 0 || i >= trend.length) {
                            return const SizedBox.shrink();
                          }
                          return Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              '${trend[i].month.month}月',
                              style: TextStyle(
                                fontSize: 10,
                                color: Colors.grey.shade600,
                              ),
                            ),
                          );
                        },
                      ),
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

  Widget _buildRankCard(
    AppState app,
    List<MapEntry<String, int>> entries,
    int total,
    String currency,
  ) {
    if (entries.isEmpty || total <= 0) {
      return _emptyCard('本月暂无支出分类排行');
    }
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '分类排行',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            for (var i = 0; i < entries.length; i++) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 22,
                          height: 22,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: _categoryColor(
                              app,
                              entries[i].key,
                              i,
                            ).withValues(alpha: 0.18),
                            shape: BoxShape.circle,
                          ),
                          child: Text(
                            '${i + 1}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: _categoryColor(app, entries[i].key, i),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _categoryName(app, entries[i].key),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Text(
                          formatMoney(entries[i].value, currency: currency),
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 52,
                          child: Text(
                            '${statsPercent(entries[i].value, total).toStringAsFixed(1)}%',
                            textAlign: TextAlign.right,
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.grey.shade600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: (entries[i].value / total)
                            .clamp(0.0, 1.0)
                            .toDouble(),
                        minHeight: 6,
                        color: _categoryColor(app, entries[i].key, i),
                        backgroundColor: Colors.grey.shade200,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _dot(Color color) => Container(
    width: 10,
    height: 10,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );

  Widget _emptyCard(String text) => Card(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 16),
      child: Center(
        child: Column(
          children: [
            Icon(
              Icons.insert_chart_outlined,
              size: 40,
              color: Colors.grey.shade400,
            ),
            const SizedBox(height: 8),
            Text(text, style: TextStyle(color: Colors.grey.shade600)),
          ],
        ),
      ),
    ),
  );
}

String _compactYuan(double v) {
  if (v >= 10000) return '${(v / 10000).toStringAsFixed(1)}万';
  return v.toStringAsFixed(0);
}
