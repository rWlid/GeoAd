import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:geo_ad/shared/ad_row.dart';
import 'package:geo_ad/shared/branch_status.dart';
import 'package:geo_ad/orders/customer_order_card.dart';
import 'package:geo_ad/home_screen.dart';
import 'package:geo_ad/orders/notifications_screen.dart';
import 'package:geo_ad/orders/order_status.dart';
import 'package:geo_ad/orders/seller_order_card.dart';
import 'package:geo_ad/seller/my_spot.dart';

// The "الطلبات" tab. A store sees only "الواردة" (it can't buy). A person
// sees "طلباتي", plus "الواردة" (opened first) once he sells. Reloads
// quietly every 5 seconds (no spinner), and redraws every second for the
// countdowns.
class OrdersScreen extends StatefulWidget {
  const OrdersScreen({super.key});

  @override
  State<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends State<OrdersScreen> {
  final _db = Supabase.instance.client;
  bool? _isBusiness; // can sell: a store or an individual seller; null = not known yet
  bool _isStore = false; // a store: incoming orders only
  bool _showIncoming = true; // for a store: "الواردة" first
  List<Map<String, dynamic>>? _mine; // null = still loading
  List<Map<String, dynamic>> _incoming = [];
  List _stock = []; // stock rows for the products in new orders
  String _box = 'new'; // the seller's chosen box
  bool _loadFailed = false;
  Timer? _reloadTimer;
  Timer? _clockTimer;

  @override
  void initState() {
    super.initState();
    loadOrders();
    _reloadTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => loadOrders(),
    );
    _clockTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => setState(() {}),
    );
    openOrderId.addListener(openOrder);
  }

  @override
  void dispose() {
    _reloadTimer?.cancel();
    _clockTimer?.cancel();
    openOrderId.removeListener(openOrder);
    super.dispose();
  }

  // Shows one order (from the banner or a notification): an incoming one
  // in its own box under "الواردة", my own one under "طلباتي".
  Future<void> openOrder() async {
    final id = openOrderId.value;
    if (id == null) return;
    openOrderId.value = null;
    await loadOrders(); // it may be newer than the last load
    if (!mounted) return;
    setState(() {
      _showIncoming = false;
      for (final order in _incoming) {
        if (order['id'] == id) {
          _showIncoming = true;
          _box = boxOf(order);
        }
      }
    });
  }

  // One query gets every order I may read: the database only returns my
  // own orders and the orders of my branches. Mine = I'm the customer;
  // the rest are incoming (nobody can order from their own store).
  Future<void> loadOrders() async {
    final myId = _db.auth.currentUser!.id;
    try {
      // a store, or an individual who started selling (same escrow).
      // Asked again until yes: she may tap "ابدأ البيع" while the app is open.
      if (_isBusiness != true) {
        _isBusiness = await canSell();
        if (_isBusiness == true) _isStore = await isStore();
      }
      final rows = await _db
          .from('orders')
          // order_codes: the database gives the code to the customer only
          .select(
            // reviews: the customer gets their own, the seller gets the
            // ones on their branches' orders (see the reviews migrations)
            // order_items → review_items: each product's stars, seller only
            '*, order_items(*, review_items(stars)), order_codes(code), reviews(*), '
            'locations(name, stores(business_name, is_business)), disputes(*)',
          )
          .order('created_at', ascending: false);
      final mine = [
        for (final o in rows)
          if (o['customer'] == myId) o,
      ];
      final incoming = [
        for (final o in rows)
          if (o['customer'] != myId) o,
      ];
      final stock = await loadStock(incoming);
      if (!mounted) return;
      setState(() {
        _mine = mine;
        _incoming = incoming;
        _stock = stock;
        _loadFailed = false;
      });
    } catch (_) {
      if (!mounted) return;
      // Keep the last lists; only an empty first load shows the error.
      setState(() => _loadFailed = true);
    }
  }

  // The current stock of every product in the new orders.
  Future<List> loadStock(List<Map> incoming) async {
    final ids = <int>{};
    for (final order in incoming) {
      if (boxOf(order) != 'new') continue;
      for (final item in order['order_items']) {
        ids.add(item['product_id']);
      }
    }
    if (ids.isEmpty) return [];
    return _db
        .from('product_locations')
        .select('product_id, location_id, quantity')
        .inFilter('product_id', ids.toList());
  }

  @override
  Widget build(BuildContext context) {
    // a store, or someone whose number is on a branch and got its orders
    final hasIncoming = _isBusiness == true || _incoming.isNotEmpty;
    final incoming = _isStore || (hasIncoming && _showIncoming);
    return Scaffold(
      appBar: AppBar(
        title: const Text('الطلبات'),
        centerTitle: true,
        actions: const [NotificationsBell()],
      ),
      body: Column(
        children: [
          // a store has no "طلباتي", so no switch
          if (hasIncoming && !_isStore)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, label: Text('الواردة')),
                  ButtonSegment(value: false, label: Text('طلباتي')),
                ],
                selected: {_showIncoming},
                onSelectionChanged: (s) =>
                    setState(() => _showIncoming = s.first),
              ),
            ),
          // the balance is the seller's money: shown to sellers only
          if (incoming && _isBusiness == true && _mine != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Text(
                'رصيدك ${arabicPrice(escrowSum(_incoming, 'released'))}'
                ' · محجوز ${arabicPrice(escrowSum(_incoming, 'held'))}',
              ),
            ),
          if (incoming) boxChips(),
          Expanded(child: ordersBody(incoming)),
        ],
      ),
    );
  }

  // The five boxes as chips, each with its count: "جديدة (٢)".
  Widget boxChips() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Row(
        children: [
          for (final box in sellerBoxes)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: ChoiceChip(
                label: Text(
                  '${box[1]} (${arabicDigits('${countIn(box[0])}')})',
                ),
                selected: _box == box[0],
                onSelected: (_) => setState(() => _box = box[0]),
              ),
            ),
        ],
      ),
    );
  }

  // How many incoming orders are in a box.
  int countIn(String box) {
    var count = 0;
    for (final order in _incoming) {
      if (boxOf(order) == box) count++;
    }
    return count;
  }

  // The incoming orders in the chosen box, newest first.
  Widget incomingList() {
    final orders = [
      for (final o in _incoming)
        if (boxOf(o) == _box) o,
    ];
    if (_incoming.isEmpty) return const EmptyState(text: 'لا توجد طلبات واردة');
    if (orders.isEmpty) {
      for (final box in sellerBoxes) {
        if (box[0] == _box) return EmptyState(text: box[2]);
      }
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        for (final order in orders)
          SellerOrderCard(
            key: ValueKey(order['id']),
            order: order,
            stock: _stock,
            onChanged: loadOrders,
          ),
      ],
    );
  }

  // My own orders as a customer, newest first.
  Widget myList() {
    if (_mine!.isEmpty) return const EmptyState(text: 'لا توجد طلبات بعد');
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        for (final order in _mine!)
          CustomerOrderCard(
            key: ValueKey(order['id']),
            order: order,
            onChanged: loadOrders,
          ),
      ],
    );
  }

  // The spinner (or the error with a retry) until the first load ends,
  // then the incoming list or my list.
  Widget ordersBody(bool incoming) {
    if (_mine != null) return incoming ? incomingList() : myList();
    if (!_loadFailed) return const Center(child: CircularProgressIndicator());
    return Center(
      child: TextButton(
        onPressed: loadOrders,
        child: const Text('تعذّر الاتصال، حاول مرة أخرى'),
      ),
    );
  }
}
