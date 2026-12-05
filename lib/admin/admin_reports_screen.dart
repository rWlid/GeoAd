import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:geo_ad/shared/ad_row.dart';
import 'package:geo_ad/admin/admin_widgets.dart';
import 'package:geo_ad/shared/branch_status.dart';

// التقارير: the app's numbers in small tiles, under four headings. All
// numbers come from one database function, admin_report(). Reloads when
// the tab opens and on pull-to-refresh.
class AdminReportsScreen extends StatefulWidget {
  const AdminReportsScreen({
    super.key,
    required this.isOpen,
    required this.onOpenDisputes,
  });

  final bool isOpen; // this tab is on screen now
  final VoidCallback onOpenDisputes; // the "نزاعات مفتوحة" tile

  @override
  State<AdminReportsScreen> createState() => _AdminReportsScreenState();
}

class _AdminReportsScreenState extends State<AdminReportsScreen> {
  Map? _report; // null = not loaded yet
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    loadReport();
  }

  // The tab was just opened again: fresh numbers.
  @override
  void didUpdateWidget(AdminReportsScreen old) {
    super.didUpdateWidget(old);
    if (widget.isOpen && !old.isOpen) loadReport();
  }

  // Loads the one row of numbers.
  Future<void> loadReport() async {
    try {
      final report = await Supabase.instance.client.rpc('admin_report');
      if (!mounted) return;
      setState(() {
        _report = report;
        _failed = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final report = _report;
    if (report == null && !_failed) {
      return const Center(child: CircularProgressIndicator());
    }
    return RefreshIndicator(
      onRefresh: loadReport,
      child: report == null
          ? const EmptyList(
              icon: Icons.cloud_off,
              text: 'تعذّر تحميل التقارير، اسحب للتحديث',
            )
          : ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: sections(report),
            ),
    );
  }

  // The four groups of tiles.
  List<Widget> sections(Map report) {
    final openDisputes = report['disputes_open'];
    return [
      heading('المستخدمون'),
      grid([
        tile(count(report['users_all']), 'كل المستخدمين'),
        tile(count(report['users_stores']), 'متاجر'),
        tile(count(report['users_customers']), 'عملاء'),
        tile(count(report['users_blocked']), 'موقوفون'),
      ]),
      heading('الإعلانات'),
      grid([
        tile(count(report['ads_all']), 'كل الإعلانات'),
        tile(count(report['ads_active']), 'ظاهرة ومفعّلة'),
        tile(count(report['ads_hidden']), 'مخفية من الإدارة'),
      ]),
      heading('الطلبات'),
      grid([
        // What needs action comes first, in red when there is any.
        tile(
          count(openDisputes),
          'نزاعات مفتوحة',
          highlight: openDisputes > 0,
          onTap: widget.onOpenDisputes,
        ),
        tile(count(report['orders_all']), 'كل الطلبات'),
        tile(count(report['orders_in_progress']), 'جارية'),
        tile(count(report['orders_done']), 'مكتملة'),
        tile(count(report['orders_ended']), 'ملغاة ومنتهية'),
      ]),
      heading('المبالغ'),
      grid([
        tile(arabicPrice(report['money_held']), 'محجوزة'),
        tile(arabicPrice(report['money_released']), 'حُوِّلت للمتاجر'),
        tile(arabicPrice(report['money_refunded']), 'أُعيدت للعملاء'),
      ]),
    ];
  }

  // A number in Arabic digits.
  String count(int number) => arabicDigits('$number');

  // A group's title.
  Widget heading(String text) {
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 8),
      child: Text(text, style: Theme.of(context).textTheme.titleMedium),
    );
  }

  // Tiles two per row.
  Widget grid(List<Widget> tiles) {
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      childAspectRatio: 1.8,
      children: tiles,
    );
  }

  // One tile: a big number and a short label. [highlight] paints it in
  // the error color.
  Widget tile(
    String value,
    String label, {
    bool highlight = false,
    VoidCallback? onTap,
  }) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final textColor = highlight ? colors.onErrorContainer : null;
    return Card(
      margin: EdgeInsets.zero,
      color: highlight ? colors.errorContainer : null,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.headlineSmall?.copyWith(color: textColor),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: textColor ?? colors.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
