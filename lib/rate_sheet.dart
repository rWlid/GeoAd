import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'order_status.dart';
import 'rating_stars.dart';

// "قيّم تجربتك": four rows of stars and an optional comment. "إرسال
// التقييم" works once every row has stars. Closes with true when saved.
class RateSheet extends StatefulWidget {
  const RateSheet({super.key, required this.order});

  final Map order;

  @override
  State<RateSheet> createState() => _RateSheetState();
}

class _RateSheetState extends State<RateSheet> {
  final _stars = {for (final c in ratingCategories) c[0]: 0}; // 0 = not yet
  final _comment = TextEditingController();
  bool _sending = false;
  String? _error; // the last error, shown above the button

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  bool get allRated => !_stars.values.contains(0);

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
            for (final category in ratingCategories)
              StarPicker(
                label: category[1],
                value: _stars[category[0]]!,
                onChanged: (v) => setState(() => _stars[category[0]] = v),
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
