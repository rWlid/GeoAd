import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:geo_ad/shared/ad_row.dart';
import 'package:geo_ad/admin/admin_widgets.dart';
import 'package:geo_ad/shared/branch_status.dart';
import 'package:geo_ad/seller/sales_charts.dart';

// The words for counting pieces, used by countText: "بيع ١٢ قطعة".
const pieceWords = ['قطعة واحدة', 'قطعتان', 'قطع', 'قطعة'];

// إحصائيات المبيعات: the seller's completed sales in the chosen period
// and branch: one summary sentence, four tiles, three graphs, the top
// products and the sales of each branch. All numbers come from one
// database function, seller_stats(). A chip, the branch menu or
// pull-to-refresh reloads.
class SalesStatsScreen extends StatefulWidget {
  const SalesStatsScreen({super.key});

  @override
  State<SalesStatsScreen> createState() => _SalesStatsScreenState();
}

class _SalesStatsScreenState extends State<SalesStatsScreen> {
  Map? _stats; // null = not loaded yet
  bool _failed = false; // the last load failed
  bool _loading = false; // a new chip's numbers are on the way
  String _period = '30'; // the chip: '7', '30' or 'all'
  int? _branch; // the chosen branch's id; null = all my branches
  // My branches for the menu, from the last "all branches" answer, so
  // their order doesn't change while one branch is shown.
  List _branches = [];

  @override
  void initState() {
    super.initState();
    loadStats();
  }

  // Loads the numbers of the chosen period and branch. An answer that
  // arrives for a choice that is no longer selected is ignored.
  Future<void> loadStats() async {
    final period = _period;
    final branch = _branch;
    try {
      final stats = await Supabase.instance.client.rpc(
        'seller_stats',
        params: {
          'p_days': int.tryParse(period), // 'all' → null = all time
          'p_branch': branch,
        },
      );
      if (!mounted || period != _period || branch != _branch) return;
      setState(() {
        _stats = stats;
        if (branch == null) _branches = stats['by_branch'];
        _failed = false;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || period != _period || branch != _branch) return;
      setState(() {
        _failed = true;
        _loading = false;
      });
      // The old numbers stay on screen; just say the update failed.
      if (_stats != null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('تعذّر تحديث الإحصائيات')));
      }
    }
  }

  // A chip was tapped: keep the old numbers and show the thin bar.
  void choosePeriod(String period) {
    if (period == _period) return;
    setState(() {
      _period = period;
      _loading = true;
    });
    loadStats();
  }

  // A branch was chosen (null = all): the same as a chip.
  void chooseBranch(int? branch) {
    if (branch == _branch) return;
    setState(() {
      _branch = branch;
      _loading = true;
    });
    loadStats();
  }

  @override
  Widget build(BuildContext context) {
    final stats = _stats;
    return Scaffold(
      appBar: AppBar(title: const Text('إحصائيات المبيعات'), centerTitle: true),
      body: stats == null && !_failed
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                if (_branches.length > 1) branchMenu(),
                ChipsRow(
                  options: const [
                    ['7', 'آخر ٧ أيام'],
                    ['30', 'آخر ٣٠ يومًا'],
                    ['all', 'الكل'],
                  ],
                  selected: _period,
                  onSelected: choosePeriod,
                ),
                // Always 4 high, with or without the bar, so nothing jumps.
                SizedBox(
                  height: 4,
                  child: _loading ? const LinearProgressIndicator() : null,
                ),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: loadStats,
                    child: content(stats),
                  ),
                ),
              ],
            ),
    );
  }

  // The branch menu, full width: كل الفروع first, then my branches.
  Widget branchMenu() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: DropdownMenu<int?>(
        initialSelection: _branch,
        expandedInsets: EdgeInsets.zero,
        label: const Text('الفرع'),
        onSelected: chooseBranch,
        dropdownMenuEntries: [
          const DropdownMenuEntry(value: null, label: 'كل الفروع'),
          for (final branch in _branches)
            DropdownMenuEntry(value: branch['id'], label: branch['name']),
        ],
      ),
    );
  }

  // Under the chips: the error, the empty state, or the numbers.
  Widget content(Map? stats) {
    if (stats == null) {
      return const EmptyList(
        icon: Icons.cloud_off,
        text: 'تعذّر التحميل، اسحب للتحديث',
      );
    }
    if (stats['done'] == 0) {
      return const EmptyList(
        icon: Icons.insights_outlined,
        text:
            'لا توجد مبيعات مكتملة في هذه الفترة بعد. '
            'ستظهر هنا بعد أول طلب تسلّمه العميل.',
      );
    }
    final grey = Theme.of(context).colorScheme.onSurfaceVariant;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: [
        summary(stats),
        const SizedBox(height: 12),
        tiles(stats),
        const SizedBox(height: 8),
        Text(
          'لم تكتمل: المرفوضة والملغاة والمنتهية',
          style: TextStyle(fontSize: 12, color: grey),
        ),
        ...sections(stats),
      ],
    );
  }

  // The three graphs and the top products, each in its own card.
  List<Widget> sections(Map stats) {
    final grey = Theme.of(context).colorScheme.onSurfaceVariant;
    return [
      section(
        'مبيعاتك يومًا بيوم',
        'مبلغ الطلبات المكتملة في كل يوم',
        DailySalesChart(days: stats['by_date']),
      ),
      section(
        'أيام الأسبوع',
        'عدد الطلبات المكتملة في كل يوم من أيام الأسبوع',
        WeekdayChart(counts: stats['by_day']),
      ),
      section(
        'ساعات اليوم',
        'عدد الطلبات المكتملة حسب ساعة الطلب',
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            HourChart(counts: stats['by_hour']),
            Text(
              'أكثر ساعة: ${hourText(bestIndex(stats['by_hour']))}',
              style: TextStyle(color: grey),
            ),
          ],
        ),
      ),
      section(
        'الأكثر مبيعًا',
        'المنتجات التي بعت منها أكثر عدد من القطع',
        topProducts(stats['top_products']),
      ),
      if (_branch == null && stats['by_branch'].length > 1)
        section(
          'مبيعات الفروع',
          'مبلغ الطلبات المكتملة في كل فرع، اضغط على فرع لعرضه وحده',
          branchSales(stats['by_branch']),
        ),
    ];
  }

  // One card: a short bold title, one grey line saying what it shows,
  // then the graph or list.
  Widget section(String title, String help, Widget child) {
    final grey = Theme.of(context).colorScheme.onSurfaceVariant;
    return Card(
      margin: const EdgeInsets.only(top: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
            Text(help, style: TextStyle(fontSize: 12, color: grey)),
            const SizedBox(height: 16),
            child,
          ],
        ),
      ),
    );
  }

  // The top 5 products, each bar measured against the first one.
  Widget topProducts(List products) {
    final num most = products.first['sold'];
    return Column(
      children: [
        for (var i = 0; i < products.length; i++)
          barRow(
            leading: rankCircle(i + 1),
            name: products[i]['name'],
            value: products[i]['sold'] / most,
            detail: 'بيع ${countText(products[i]['sold'], pieceWords)}',
            money: products[i]['money'],
          ),
      ],
    );
  }

  // مبيعات الفروع: each branch against the best-selling one. Tapping a
  // branch chooses it in the menu above.
  Widget branchSales(List branches) {
    final num most = branches.first['sales'];
    return Column(
      children: [
        for (final branch in branches)
          InkWell(
            onTap: () => chooseBranch(branch['id']),
            child: barRow(
              name: branch['name'],
              value: branch['sales'] / most,
              detail: countText(branch['done'], orderWords),
              money: branch['sales'],
            ),
          ),
      ],
    );
  }

  // A product's rank in a small circle.
  Widget rankCircle(int rank) {
    final colors = Theme.of(context).colorScheme;
    return CircleAvatar(
      radius: 12,
      backgroundColor: colors.primaryContainer,
      child: Text(
        arabicDigits('$rank'),
        style: TextStyle(fontSize: 12, color: colors.onPrimaryContainer),
      ),
    );
  }

  // One row of a list: [leading] if any, the name, a thin bar, a grey
  // detail line, and the money on the left.
  Widget barRow({
    Widget? leading,
    required String name,
    required double value,
    required String detail,
    required num money,
  }) {
    final grey = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          if (leading != null) ...[leading, const SizedBox(width: 12)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 4),
                LinearProgressIndicator(
                  value: value,
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(3),
                ),
                const SizedBox(height: 4),
                Text(detail, style: TextStyle(fontSize: 12, color: grey)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(arabicPrice(money)),
        ],
      ),
    );
  }

  // One sentence: the best weekday and the busiest time of day.
  Widget summary(Map stats) {
    final colors = Theme.of(context).colorScheme;
    const bold = TextStyle(fontWeight: FontWeight.bold);
    final hour = bestIndex(stats['by_hour']);
    return Card(
      margin: EdgeInsets.zero,
      color: colors.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Text.rich(
          TextSpan(
            style: TextStyle(color: colors.onPrimaryContainer),
            children: [
              const TextSpan(text: 'أفضل يوم لك: '),
              TextSpan(text: dayNames[bestIndex(stats['by_day'])], style: bold),
              const TextSpan(text: '، وأكثر وقت تصلك فيه الطلبات: '),
              TextSpan(
                text: '${periodName(hour)} (${hourText(hour)})',
                style: bold,
              ),
            ],
          ),
        ),
      ),
    );
  }

  // The four numbers, two per row, like التقارير. There is at least one
  // completed order here (else the empty state shows), so the average
  // never divides by 0.
  Widget tiles(Map stats) {
    final num sales = stats['sales'];
    final int done = stats['done'];
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      childAspectRatio: 1.8,
      children: [
        tile(arabicPrice(sales), 'المبيعات'),
        tile(arabicDigits('$done'), 'طلبات مكتملة'),
        tile(arabicPrice((sales / done).round()), 'متوسط الطلب'),
        tile(arabicDigits('${stats['not_done']}'), 'لم تكتمل'),
      ],
    );
  }

  // One tile: a big number and a short grey label. A long number shrinks
  // to fit instead of being cut off.
  Widget tile(String value, String label) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(value, style: theme.textTheme.headlineSmall),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
