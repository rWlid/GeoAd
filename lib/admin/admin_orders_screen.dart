import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:geo_ad/shared/ad_row.dart';
import 'package:geo_ad/admin/admin_order_sheet.dart';
import 'package:geo_ad/admin/admin_widgets.dart';
import 'package:geo_ad/shared/branch_status.dart';
import 'package:geo_ad/orders/notifications_screen.dart';
import 'package:geo_ad/orders/order_status.dart';

// The columns the admin loads for each order: items, customer and store
// (النزاعات loads them too). Never order_codes: the handover code stays
// private.
const adminOrderColumns =
    '*, order_items(name, price, quantity), profiles(name, phone), '
    'locations(name, stores(business_name))';

// الطلبات: the last 100 orders, read only, newest first, with five chips.
// Refreshes quietly every 10 seconds while this tab is on screen.
class AdminOrdersScreen extends StatefulWidget {
  const AdminOrdersScreen({super.key, required this.isOpen});

  final bool isOpen; // this tab is on screen now

  @override
  State<AdminOrdersScreen> createState() => _AdminOrdersScreenState();
}

class _AdminOrdersScreenState extends State<AdminOrdersScreen> {
  // Each chip: key, label, and the line when it is empty.
  static const filters = [
    ['all', 'الكل', 'لا توجد طلبات'],
    ['running', 'جارية', 'لا توجد طلبات جارية'],
    ['done', 'مكتملة', 'لا توجد طلبات مكتملة'],
    ['ended', 'ملغاة ومنتهية', 'لا توجد طلبات ملغاة أو منتهية'],
    ['dispute', 'نزاع', 'لا توجد طلبات عليها نزاع'],
  ];

  List _orders = [];
  String _filter = 'all';
  bool _loading = true;
  bool _failed = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    loadOrders();
    _timer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (widget.isOpen) loadOrders();
    });
  }

  // The tab was just opened again: fresh orders.
  @override
  void didUpdateWidget(AdminOrdersScreen old) {
    super.didUpdateWidget(old);
    if (widget.isOpen && !old.isOpen) loadOrders();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  // Loads the last 100 orders, newest first.
  Future<void> loadOrders() async {
    try {
      final orders = await Supabase.instance.client
          .from('orders')
          .select('$adminOrderColumns, disputes(*)')
          .order('id', ascending: false)
          .limit(100);
      if (!mounted) return;
      setState(() {
        _orders = orders;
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

  // Is this order in the chip [filter]?
  bool isIn(Map order, String filter) {
    final status = currentStatus(order);
    switch (filter) {
      case 'running':
        return ['pending', 'accepted', 'paid'].contains(status);
      case 'done':
        return status == 'done';
      case 'ended':
        return ['rejected', 'cancelled', 'expired'].contains(status);
      case 'dispute':
        return disputeOf(order) != null;
      default:
        return true;
    }
  }

  // How many loaded orders are in the chip [filter].
  int countIn(String filter) {
    var count = 0;
    for (final order in _orders) {
      if (isIn(order, filter)) count++;
    }
    return count;
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final orders = [
      for (final order in _orders)
        if (isIn(order, _filter)) order,
    ];
    return Column(
      children: [
        ChipsRow(
          options: [
            for (final filter in filters)
              [
                filter[0],
                '${filter[1]} (${arabicDigits('${countIn(filter[0])}')})',
              ],
          ],
          selected: _filter,
          onSelected: (key) => setState(() => _filter = key),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: loadOrders,
            child: _failed && _orders.isEmpty
                ? const EmptyList(
                    icon: Icons.cloud_off,
                    text: 'تعذّر تحميل الطلبات، اسحب للتحديث',
                  )
                : orders.isEmpty
                ? EmptyList(icon: Icons.receipt_long, text: emptyText())
                : ListView.builder(
                    physics: const AlwaysScrollableScrollPhysics(),
                    itemCount: orders.length,
                    itemBuilder: (context, i) => orderRow(orders[i]),
                  ),
          ),
        ),
      ],
    );
  }

  // The open chip's empty line.
  String emptyText() {
    for (final filter in filters) {
      if (filter[0] == _filter) return filter[2];
    }
    return '';
  }

  // One order: number and store (+ "نزاع مفتوح"), customer and total,
  // status and where the money is, and how long ago. Tap for details.
  Widget orderRow(Map order) {
    final dispute = disputeOf(order);
    final grey = TextStyle(
      fontSize: 12,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    return ListTile(
      onTap: () => showAdminOrderSheet(context, order),
      isThreeLine: true,
      title: Row(
        children: [
          Flexible(
            child: Text(
              '${shortNumber(order)} · ${storeNameOf(order)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (dispute != null && dispute['status'] == 'open') ...[
            const SizedBox(width: 8),
            const RedLabel('نزاع مفتوح'),
          ],
        ],
      ),
      subtitle: Text(
        '${customerNameOf(order)} · ${arabicPrice(order['total'])}\n'
        '${adminStatusText(currentStatus(order))} · '
        'المبلغ: ${escrowText(order['escrow'])}',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Text(timeAgo(order['created_at']), style: grey),
    );
  }
}
