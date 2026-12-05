import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:geo_ad/shared/ad_row.dart';
import 'package:geo_ad/admin/admin_orders_screen.dart';
import 'package:geo_ad/admin/admin_resolve_dialog.dart';
import 'package:geo_ad/admin/admin_widgets.dart';
import 'package:geo_ad/messages/dispute_chat_screen.dart';
import 'package:geo_ad/shared/branch_status.dart';
import 'package:geo_ad/orders/notifications_screen.dart';
import 'package:geo_ad/orders/order_status.dart';

// النزاعات: the customers' reported problems. While a dispute is open the
// money stays held, and only the admin decides where it goes: back to the
// customer or on to the store (resolve_dispute in the database).
class AdminDisputesScreen extends StatefulWidget {
  const AdminDisputesScreen({
    super.key,
    required this.isOpen,
    required this.onChanged,
  });

  final bool isOpen; // this tab is on screen now
  final VoidCallback onChanged; // a dispute was resolved: update the badge

  @override
  State<AdminDisputesScreen> createState() => _AdminDisputesScreenState();
}

class _AdminDisputesScreenState extends State<AdminDisputesScreen> {
  List _disputes = [];
  String _filter = 'open'; // 'open' or 'closed'
  int? _busyId; // the dispute being resolved now
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    loadDisputes();
  }

  // The tab was just opened again: fresh disputes.
  @override
  void didUpdateWidget(AdminDisputesScreen old) {
    super.didUpdateWidget(old);
    if (widget.isOpen && !old.isOpen) loadDisputes();
  }

  // Loads every dispute, newest first, each with its order.
  Future<void> loadDisputes() async {
    try {
      final disputes = await Supabase.instance.client
          .from('disputes')
          .select('*, orders($adminOrderColumns)')
          .order('id', ascending: false);
      if (!mounted) return;
      setState(() {
        _disputes = disputes;
        _loading = false;
        _failed = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  // Asks (with an optional note), then refunds or releases the money and
  // updates the card in place.
  Future<void> resolve(Map dispute, bool refund) async {
    final note = await showDialog<String>(
      context: context,
      builder: (_) => ResolveDialog(order: dispute['orders'], refund: refund),
    );
    if (note == null || !mounted) return; // null = "تراجع"
    setState(() => _busyId = dispute['id']);
    final error = await callOrderFunction('resolve_dispute', {
      'p_dispute': dispute['id'],
      'p_refund': refund,
      'p_note': note,
    });
    if (!mounted) return;
    setState(() {
      _busyId = null;
      if (error == null) {
        dispute['status'] = refund ? 'refunded' : 'released';
        dispute['admin_note'] = note.isEmpty ? null : note;
      }
    });
    final done = refund ? 'أُعيد المبلغ للعميل' : 'حُوِّل المبلغ للمتجر';
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(error ?? done)));
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    // The disputes in the open chip, and how many are open.
    final shown = [];
    var openCount = 0;
    for (final dispute in _disputes) {
      final isOpen = dispute['status'] == 'open';
      if (isOpen) openCount++;
      if (_filter == 'open' && isOpen) shown.add(dispute);
      if (_filter == 'closed' && !isOpen) shown.add(dispute);
    }
    return Column(
      children: [
        ChipsRow(
          options: [
            ['open', 'مفتوحة (${arabicDigits('$openCount')})'],
            ['closed', 'مغلقة'],
          ],
          selected: _filter,
          onSelected: (key) => setState(() => _filter = key),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: loadDisputes,
            child: _failed && _disputes.isEmpty
                ? const EmptyList(
                    icon: Icons.cloud_off,
                    text: 'تعذّر تحميل النزاعات، اسحب للتحديث',
                  )
                : shown.isEmpty
                ? EmptyList(
                    icon: Icons.gavel,
                    text: _filter == 'open'
                        ? 'لا توجد نزاعات مفتوحة'
                        : 'لا توجد نزاعات مغلقة',
                  )
                : ListView.builder(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(16),
                    itemCount: shown.length,
                    itemBuilder: (context, i) => disputeCard(shown[i]),
                  ),
          ),
        ),
      ],
    );
  }

  // One dispute: order, store, customer, items, total, the reason and
  // note, then the two buttons (open) or the decision (closed).
  Widget disputeCard(Map dispute) {
    final order = dispute['orders'];
    final text = Theme.of(context).textTheme;
    final grey = TextStyle(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${shortNumber(order)} · ${storeNameOf(order)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.titleMedium,
                  ),
                ),
                Text(timeAgo(dispute['created_at']), style: grey),
              ],
            ),
            Text('العميل: ${customerNameOf(order)}', style: grey),
            const SizedBox(height: 8),
            Text(itemsLine(order)),
            Text(arabicPrice(order['total']), style: text.titleMedium),
            const SizedBox(height: 8),
            Text(
              'السبب: ${reasonText(dispute['reason'])}',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            if (dispute['note'] != null) Text(dispute['note']),
            SupportChatButton(dispute: dispute),
            const SizedBox(height: 8),
            if (dispute['status'] == 'open')
              resolveButtons(dispute)
            else
              Text(
                'قرار الإدارة: ${decisionText(dispute['status'])}'
                '${dispute['admin_note'] == null ? '' : '\nملاحظة الإدارة: ${dispute['admin_note']}'}',
              ),
          ],
        ),
      ),
    );
  }

  // "إعادة المبلغ للعميل" and "تحويل المبلغ للمتجر", one under the other;
  // a spinner while busy, and both are off while any dispute is busy.
  Widget resolveButtons(Map dispute) {
    if (_busyId == dispute['id']) return const Center(child: SmallSpinner());
    final free = _busyId == null;
    const tall = Size.fromHeight(48);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton(
          style: OutlinedButton.styleFrom(minimumSize: tall),
          onPressed: free ? () => resolve(dispute, true) : null,
          child: const Text('إعادة المبلغ للعميل'),
        ),
        const SizedBox(height: 8),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: tall),
          onPressed: free ? () => resolve(dispute, false) : null,
          child: const Text('تحويل المبلغ للمتجر'),
        ),
      ],
    );
  }
}
