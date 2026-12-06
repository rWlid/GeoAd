import 'package:flutter/material.dart';

import 'package:geo_ad/seller/my_spot.dart';

// "عندك شيء تبيعه؟": invites an individual to start selling. Tapping
// "ابدأ البيع" creates his spot, then calls onStarted.
class StartSellingCard extends StatefulWidget {
  const StartSellingCard({super.key, required this.onStarted});

  final VoidCallback onStarted;

  @override
  State<StartSellingCard> createState() => _StartSellingCardState();
}

class _StartSellingCardState extends State<StartSellingCard> {
  bool _saving = false;

  // Creates my spot and tells me I can sell now.
  Future<void> _start() async {
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await getMySpot();
      widget.onStarted();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('صار بإمكانك البيع الآن')));
    } catch (_) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('تعذّر الحفظ، حاول مرة أخرى')),
        );
    }
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.sell_outlined, color: theme.colorScheme.primary),
                const SizedBox(width: 12),
                Text('عندك شيء تبيعه؟', style: theme.textTheme.titleMedium),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'أضف منتجاتك وبِع لمن حولك، بدون فروع',
              style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton(
                onPressed: _saving ? null : _start,
                child: const Text('ابدأ البيع'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
