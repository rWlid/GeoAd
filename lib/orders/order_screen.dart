import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:geo_ad/shared/ad_row.dart';
import 'package:geo_ad/shared/branch_status.dart';
import 'package:geo_ad/home_screen.dart';
import 'package:geo_ad/orders/order_status.dart';

// The customer picks how many of each product to order from ONE branch,
// then taps "اطلب" once. Uses the data the map already loaded; the
// database checks the stock again when the order is placed.
class OrderScreen extends StatefulWidget {
  const OrderScreen({super.key, required this.branch, this.firstAd});

  final Map branch;
  final Map? firstAd; // opened from an offer: its products come first

  @override
  State<OrderScreen> createState() => _OrderScreenState();
}

class _OrderScreenState extends State<OrderScreen> {
  final _db = Supabase.instance.client;
  final Map<int, int> _counts = {}; // product id → how many
  bool _sending = false;

  // The branch's products from its active offers, each product once.
  List<Map> get products {
    final ads = [if (widget.firstAd != null) widget.firstAd!];
    for (final ad in widget.branch['ads']) {
      if (ad['is_active'] == true) ads.add(ad);
    }
    final result = <Map>[];
    final seen = <int>{};
    for (final ad in ads) {
      for (final product in ad['products']) {
        if (seen.add(product['id'])) result.add(product);
      }
    }
    return result;
  }

  // How many of a product this branch has. null = a service, no limit.
  int? stockOf(Map product) {
    if (product['is_service'] == true) return null;
    for (final row in product['product_locations']) {
      if (row['location_id'] == widget.branch['id']) return row['quantity'];
    }
    return 0;
  }

  // Why this branch can't take orders now, or null when it can.
  String? get blockedReason {
    if (widget.branch['owner'] == _db.auth.currentUser!.id) {
      return 'لا يمكنك الطلب من متجرك';
    }
    final isFixed = widget.branch['type'] == 'fixed';
    if (isFixed && !isOpenNow(widget.branch['branch_hours'])) {
      return 'الفرع مغلق الآن';
    }
    return null;
  }

  // Sends the order, then opens it in "الطلبات" (under "طلباتي").
  Future<void> placeOrder() async {
    setState(() => _sending = true);
    final items = [
      for (final id in _counts.keys)
        if (_counts[id]! > 0) {'product_id': id, 'quantity': _counts[id]},
    ];
    try {
      final orderId = await _db.rpc(
        'place_order',
        params: {'branch_id': widget.branch['id'], 'items': items},
      );
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.popUntil(context, (route) => route.isFirst);
      showOrder(orderId);
      messenger.showSnackBar(const SnackBar(content: Text('تم إرسال طلبك')));
    } catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(errorText(e))));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.branch['stores']?['business_name'] ?? 'اطلب'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            isIndividualSpot(widget.branch)
                ? 'اطلب من ${widget.branch['name'] ?? 'البائع'}، والاستلام منه'
                : 'اطلب من ${widget.branch['name'] ?? 'هذا الفرع'}، والاستلام من الفرع',
          ),
          const SizedBox(height: 8),
          for (final product in products) productRow(product),
        ],
      ),
      bottomNavigationBar: bottomBar(),
    );
  }

  // One product: photo, name, price, and the − ٠ + stepper.
  Widget productRow(Map product) {
    final theme = Theme.of(context);
    final inStock = inStockAt(product, widget.branch['id']);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          ProductImage(path: product['image_path'], width: 56, height: 56),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(product['name'], style: theme.textTheme.titleMedium),
                Text(
                  arabicPrice(product['price']),
                  style: TextStyle(color: theme.colorScheme.primary),
                ),
              ],
            ),
          ),
          if (inStock) stepper(product) else const Text('غير متوفر'),
        ],
      ),
    );
  }

  // + on the right (the start in Arabic), the count, − on the left.
  // + stops at the branch's stock.
  Widget stepper(Map product) {
    final id = product['id'] as int;
    final count = _counts[id] ?? 0;
    final stock = stockOf(product);
    final canAdd = stock == null || count < stock;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          icon: const Icon(Icons.add),
          onPressed: canAdd
              ? () => setState(() => _counts[id] = count + 1)
              : null,
        ),
        Text(
          arabicDigits('$count'),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        IconButton(
          icon: const Icon(Icons.remove),
          onPressed: count > 0
              ? () => setState(() => _counts[id] = count - 1)
              : null,
        ),
      ],
    );
  }

  // The fixed bar: "٣ منتجات · ١٣٥ ر.س", the "اطلب" button, one hint line.
  Widget bottomBar() {
    var count = 0;
    num total = 0;
    for (final product in products) {
      final n = _counts[product['id']] ?? 0;
      count += n;
      total += n * product['price'];
    }
    final reason = blockedReason;
    final words = ['منتج واحد', 'منتجان', 'منتجات', 'منتجًا'];
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (count > 0)
              Text('${countText(count, words)} · ${arabicPrice(total)}'),
            const SizedBox(height: 8),
            FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
              onPressed: count == 0 || _sending || reason != null
                  ? null
                  : placeOrder,
              child: _sending
                  ? const SizedBox.square(
                      dimension: 24,
                      child: CircularProgressIndicator(),
                    )
                  : const Text('اطلب'),
            ),
            const SizedBox(height: 8),
            Text(reason ?? 'لدى البائع ٥ دقائق لقبول طلبك'),
          ],
        ),
      ),
    );
  }
}
