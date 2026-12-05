import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:geo_ad/orders/order_status.dart';
import 'package:geo_ad/ratings/rating_stars.dart';

// "قيّم تجربتك": four rows of stars for the store, one row for each
// product or service in the order, and an optional comment. "إرسال
// التقييم" works once every row has stars. Closes with true when saved.
class RateSheet extends StatefulWidget {
  const RateSheet({super.key, required this.order});

  final Map order;

  @override
  State<RateSheet> createState() => _RateSheetState();
}

class _RateSheetState extends State<RateSheet> {
  final _stars = {for (final c in ratingCategories) c[0]: 0}; // 0 = not yet
  // The stars of each product in the order, by product id.
  late final _itemStars = {
    for (final item in widget.order['order_items']) item['product_id']: 0,
  };
  final _comment = TextEditingController();
  bool _sending = false;
  String? _error; // the last error, shown above the button

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  bool get allRated =>
      !_stars.values.contains(0) && !_itemStars.values.contains(0);

  // Saves the rating through the database function, then closes.
  Future<void> sendRating() async {
    setState(() => _sending = true);
    try {
      await Supabase.instance.client.rpc(
        'rate_order',
        params: {
          'the_order_id': widget.order['id'],
          ..._stars,
          'comment': _comment.text,
          'items': [
            for (final entry in _itemStars.entries)
              {'product_id': entry.key, 'stars': entry.value},
          ],
        },
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = errorText(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final store = widget.order['locations']['stores']?['business_name'] ?? '';
    // Lifts the sheet above the keyboard while typing the comment.
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(24, 8, 24, 24 + keyboard),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('قيّم تجربتك', style: theme.textTheme.headlineSmall),
            Text('$store، ${orderNumber(widget.order)}'),
            const SizedBox(height: 16),
            Text('المتجر', style: theme.textTheme.titleMedium),
            for (final category in ratingCategories)
              StarPicker(
                label: category[1],
                value: _stars[category[0]]!,
                onChanged: (v) => setState(() => _stars[category[0]] = v),
              ),
            const SizedBox(height: 16),
            Text('المنتجات', style: theme.textTheme.titleMedium),
            for (final item in widget.order['order_items'])
              StarPicker(
                label: item['name'],
                value: _itemStars[item['product_id']]!,
                onChanged: (v) =>
                    setState(() => _itemStars[item['product_id']] = v),
              ),
            const SizedBox(height: 16),
            TextField(
              controller: _comment,
              maxLength: 300,
              maxLines: 3,
              minLines: 2,
              decoration: const InputDecoration(
                labelText: 'تعليق (اختياري)',
                border: OutlineInputBorder(),
              ),
            ),
            if (_error != null)
              Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
            const SizedBox(height: 16),
            sendButton(),
          ],
        ),
      ),
    );
  }

  // Grey with a hint until every row has stars.
  Widget sendButton() {
    return FilledButton(
      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
      onPressed: allRated && !_sending ? sendRating : null,
      child: _sending
          ? const SizedBox.square(
              dimension: 24,
              child: CircularProgressIndicator(),
            )
          : Text(allRated ? 'إرسال التقييم' : 'اختر النجوم لكل بند'),
    );
  }
}
