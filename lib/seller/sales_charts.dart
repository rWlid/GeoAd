import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import 'package:geo_ad/shared/ad_row.dart';
import 'package:geo_ad/shared/branch_status.dart';

// The three graphs of إحصائيات المبيعات, and the small helpers that turn
// the numbers into Arabic words. Each graph takes a plain list from the
// seller_stats() json and builds one fl_chart chart.

// Short day names under the week bars, Sunday first like the database.
const shortDayNames = [
  'أحد',
  'إثنين',
  'ثلاثاء',
  'أربعاء',
  'خميس',
  'جمعة',
  'سبت',
];

// Month names for the date labels, January first.
const monthNames = [
  'يناير',
  'فبراير',
  'مارس',
  'أبريل',
  'مايو',
  'يونيو',
  'يوليو',
  'أغسطس',
  'سبتمبر',
  'أكتوبر',
  'نوفمبر',
  'ديسمبر',
];

// The words for counting orders, used by countText: "طلب واحد"، "٥ طلبات".
const orderWords = ['طلب واحد', 'طلبان', 'طلبات', 'طلبًا'];

// Every graph moves to its new numbers in the same calm way.
const chartDuration = Duration(milliseconds: 400);
const chartCurve = Curves.easeOut;

// The place of the biggest number; on a tie the first one wins (earlier
// in the week or in the day).
int bestIndex(List counts) {
  var best = 0;
  for (var i = 1; i < counts.length; i++) {
    if (counts[i] > counts[best]) best = i;
  }
  return best;
}

// The part of the day an hour (0–23) is in, for the summary line.
String periodName(int hour) {
  if (hour < 5) return 'الليل';
  if (hour < 12) return 'الصباح';
  if (hour < 15) return 'الظهر';
  if (hour < 18) return 'العصر';
  return 'المساء';
}

// An hour on a 12-hour clock: 0 → 12, 13 → 1.
int twelveHour(int hour) => hour % 12 == 0 ? 12 : hour % 12;

// An hour as people say it: 0 → "١٢ ص", 20 → "٨ م".
String clockText(int hour) {
  final suffix = hour < 12 ? 'ص' : 'م';
  return '${arabicDigits('${twelveHour(hour)}')} $suffix';
}

// One hour as a range: 20 → "٨–٩ م", 11 → "١١ ص–١٢ م". The ص/م is
// written once when both ends share it.
String hourText(int hour) {
  final next = (hour + 1) % 24;
  if ((hour < 12) == (next < 12)) {
    return '${arabicDigits('${twelveHour(hour)}')}–${clockText(next)}';
  }
  return '${clockText(hour)}–${clockText(next)}';
}

// A database date as people say it: "2026-12-03" → "٣ ديسمبر".
String dateText(String day) {
  final date = DateTime.parse(day);
  return '${arabicDigits('${date.day}')} ${monthNames[date.month - 1]}';
}

// The point or bar to show a tooltip for after [event]. fl_chart on its
// own hides the tooltip as soon as the finger lifts, so a quick tap
// showed nothing; here a tap keeps it open until the next tap.
// [index] is what the touch hit (null = nothing), [old] what was shown.
int? touchedAfter(FlTouchEvent event, int? old, int? index) {
  return event is FlTapUpEvent || event.isInterestedForInteractions
      ? index
      : old;
}

// مبيعاتك يومًا بيوم: one point per day, y = that day's sales.
class DailySalesChart extends StatefulWidget {
  const DailySalesChart({super.key, required this.days});

  final List days; // [{"day": "2026-12-01", "sales": 350}, ...]

  @override
  State<DailySalesChart> createState() => _DailySalesChartState();
}

class _DailySalesChartState extends State<DailySalesChart> {
  int? touched; // the day whose tooltip is open

  @override
  void didUpdateWidget(DailySalesChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.days != oldWidget.days) touched = null; // new period/branch
  }

  @override
  Widget build(BuildContext context) {
    final days = widget.days;
    final colors = Theme.of(context).colorScheme;
    // About 4 dates under the chart, never crowded.
    final step = (days.length / 4).ceil();
    final line = LineChartBarData(
      spots: [
        for (var i = 0; i < days.length; i++)
          FlSpot(i.toDouble(), (days[i]['sales'] as num).toDouble()),
      ],
      showingIndicators: [?touched],
      isCurved: true,
      preventCurveOverShooting: true, // never dips below 0
      color: colors.primary,
      barWidth: 3,
      dotData: const FlDotData(show: false),
      belowBarData: BarAreaData(
        show: true,
        color: colors.primary.withValues(alpha: 0.15),
      ),
    );
    return chartBox(
      LineChart(
        LineChartData(
          minY: 0,
          gridData: softGrid(colors),
          borderData: FlBorderData(show: false),
          titlesData: chartTitles(
            colors,
            // i < days.length: while moving from 30 days to 7 the axis
            // still asks for the old, longer range for a moment.
            (i) => i < days.length && i % step == 0
                ? dateText(days[i]['day'])
                : null,
          ),
          showingTooltipIndicators: [
            if (touched != null)
              ShowingTooltipIndicators([
                LineBarSpot(line, 0, line.spots[touched!]),
              ]),
          ],
          lineTouchData: LineTouchData(
            handleBuiltInTouches: false, // we keep the tooltip ourselves
            touchSpotThreshold: 40, // a tap near a day is enough
            touchCallback: (event, response) => setState(
              () => touched = touchedAfter(
                event,
                touched,
                response?.lineBarSpots?.first.spotIndex,
              ),
            ),
            touchTooltipData: LineTouchTooltipData(
              getTooltipColor: (_) => colors.inverseSurface,
              getTooltipItems: (spots) => [
                for (final spot in spots)
                  LineTooltipItem(
                    '${dateText(days[spot.x.toInt()]['day'])}: '
                    '${arabicPrice(spot.y)}',
                    tipStyle(context),
                    textDirection: TextDirection.rtl,
                  ),
              ],
            ),
          ),
          lineBarsData: [line],
        ),
        duration: chartDuration,
        curve: chartCurve,
      ),
    );
  }
}

// أيام الأسبوع: 7 bars, Sunday → Saturday, y = completed orders.
class WeekdayChart extends StatelessWidget {
  const WeekdayChart({super.key, required this.counts});

  final List counts; // 7 numbers, Sunday first

  @override
  Widget build(BuildContext context) {
    return CountBars(
      counts: counts,
      barWidth: 18,
      label: (i) => shortDayNames[i],
      tipName: (i) => dayNames[i],
    );
  }
}

// ساعات اليوم: 24 thin bars, hour 0 → 23, y = completed orders.
class HourChart extends StatelessWidget {
  const HourChart({super.key, required this.counts});

  final List counts; // 24 numbers, midnight first

  @override
  Widget build(BuildContext context) {
    return CountBars(
      counts: counts,
      barWidth: 6,
      // every 6 hours only (١٢ ص، ٦ ص، ١٢ م، ٦ م), so they never crowd
      label: (i) => i % 6 == 0 ? clockText(i) : null,
      tipName: hourText,
    );
  }
}

// A bar per number: the best one in primary, the others in
// primaryContainer. [label] names a bar under the chart (null = none);
// [tipName] names it in the tooltip: "الخميس: ٥ طلبات".
class CountBars extends StatefulWidget {
  const CountBars({
    super.key,
    required this.counts,
    required this.barWidth,
    required this.label,
    required this.tipName,
  });

  final List counts;
  final double barWidth;
  final String? Function(int) label;
  final String Function(int) tipName;

  @override
  State<CountBars> createState() => _CountBarsState();
}

class _CountBarsState extends State<CountBars> {
  int? touched; // the bar whose tooltip is open

  @override
  void didUpdateWidget(CountBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.counts != oldWidget.counts) touched = null; // new data
  }

  @override
  Widget build(BuildContext context) {
    final counts = widget.counts;
    final barWidth = widget.barWidth;
    final tipName = widget.tipName;
    final colors = Theme.of(context).colorScheme;
    final best = bestIndex(counts);
    return chartBox(
      BarChart(
        BarChartData(
          minY: 0,
          gridData: softGrid(colors),
          borderData: FlBorderData(show: false),
          titlesData: chartTitles(colors, widget.label),
          barTouchData: BarTouchData(
            handleBuiltInTouches: false, // we keep the tooltip ourselves
            // a tap anywhere in a bar's column counts, even above a short bar
            touchExtraThreshold: EdgeInsets.only(
              left: barWidth / 2,
              right: barWidth / 2,
              top: 180,
            ),
            touchCallback: (event, response) => setState(
              () => touched = touchedAfter(
                event,
                touched,
                response?.spot?.touchedBarGroupIndex,
              ),
            ),
            touchTooltipData: BarTouchTooltipData(
              getTooltipColor: (_) => colors.inverseSurface,
              getTooltipItem: (group, groupIndex, rod, rodIndex) =>
                  BarTooltipItem(
                    '${tipName(group.x)}: '
                    '${countText(rod.toY.toInt(), orderWords)}',
                    tipStyle(context),
                    textDirection: TextDirection.rtl,
                  ),
            ),
          ),
          barGroups: [
            for (var i = 0; i < counts.length; i++)
              BarChartGroupData(
                x: i,
                showingTooltipIndicators: [if (i == touched) 0],
                barRods: [
                  BarChartRodData(
                    toY: (counts[i] as num).toDouble(),
                    width: barWidth,
                    color: i == best ? colors.primary : colors.primaryContainer,
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(barWidth / 2),
                    ),
                  ),
                ],
              ),
          ],
        ),
        duration: chartDuration,
        curve: chartCurve,
      ),
    );
  }
}

// Every graph: 180 high, and left-to-right so time runs from left to
// right and the axes don't flip in the Arabic layout.
Widget chartBox(Widget chart) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: SizedBox(height: 180, child: chart),
  );
}

// Light grey lines across only, no lines down.
FlGridData softGrid(ColorScheme colors) {
  return FlGridData(
    drawVerticalLine: false,
    getDrawingHorizontalLine: (_) =>
        FlLine(color: colors.outlineVariant, strokeWidth: 1),
  );
}

// Numbers on the left, [bottom] labels under the chart, nothing on top
// or on the right. [bottom] gives the label of point/bar i, or null.
FlTitlesData chartTitles(ColorScheme colors, String? Function(int) bottom) {
  final style = TextStyle(fontSize: 11, color: colors.onSurfaceVariant);
  const none = AxisTitles(sideTitles: SideTitles(showTitles: false));
  return FlTitlesData(
    topTitles: none,
    rightTitles: none,
    leftTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: 44,
        getTitlesWidget: (value, meta) {
          // Only whole, evenly spaced numbers: fl_chart also adds the
          // top value (e.g. 4299), which would crowd the others.
          final steps = (value / meta.appliedInterval).round();
          if (steps * meta.appliedInterval != value || value % 1 != 0) {
            return const SizedBox.shrink();
          }
          return SideTitleWidget(
            meta: meta,
            child: Text(arabicDigits('${value.toInt()}'), style: style),
          );
        },
      ),
    ),
    bottomTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: 28,
        interval: 1,
        getTitlesWidget: (value, meta) {
          final text = bottom(value.toInt());
          if (text == null) return const SizedBox.shrink();
          return SideTitleWidget(
            meta: meta,
            fitInside: SideTitleFitInsideData.fromTitleMeta(meta),
            child: Text(text, style: style),
          );
        },
      ),
    ),
  );
}

// The tooltip text: small, in the app's font, light on the dark tooltip.
TextStyle tipStyle(BuildContext context) {
  final theme = Theme.of(context);
  return theme.textTheme.bodySmall!.copyWith(
    color: theme.colorScheme.onInverseSurface,
  );
}
