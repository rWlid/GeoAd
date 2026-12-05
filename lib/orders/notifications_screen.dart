import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:geo_ad/shared/branch_status.dart';
import 'package:geo_ad/home_screen.dart';
import 'package:geo_ad/orders/order_status.dart';

// What a notification row needs: its kind, and the order's number,
// total, escrow, customer and store name to build the Arabic text.
const notificationColumns =
    'id, kind, is_read, created_at, '
    'orders(id, total, escrow, customer, locations(stores(business_name)))';

// The text of a loaded notification row, for me. I'm the seller when
// I'm not the order's customer.
String textOf(Map notification) {
  final order = notification['orders'];
  final myId = Supabase.instance.client.auth.currentUser!.id;
  return notificationText(
    notification['kind'],
    order,
    order['customer'] != myId,
  );
}

// "الآن", "قبل ٢ د", "قبل ٣ س", "قبل ٤ ي". Used by notifications and chats.
String timeAgo(String createdAt) {
  final ago = DateTime.now().difference(DateTime.parse(createdAt));
  if (ago.inMinutes < 1) return 'الآن';
  if (ago.inHours < 1) return 'قبل ${arabicDigits('${ago.inMinutes}')} د';
  if (ago.inDays < 1) return 'قبل ${arabicDigits('${ago.inHours}')} س';
  return 'قبل ${arabicDigits('${ago.inDays}')} ي';
}

// The bell in the "الطلبات" app bar, with my unread count. Opens
// "التنبيهات".
class NotificationsBell extends StatelessWidget {
  const NotificationsBell({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: unreadCount,
      builder: (context, count, _) => IconButton(
        icon: Badge(
          isLabelVisible: count > 0,
          label: Text(arabicDigits('$count')),
          child: const Icon(Icons.notifications),
        ),
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const NotificationsScreen()),
        ),
      ),
    );
  }
}

// "التنبيهات": every step of my orders as a message, newest first.
// Unread ones are bold with a dot. Opening the screen marks them read.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  final _db = Supabase.instance.client;
  List? _rows; // null = still loading

  @override
  void initState() {
    super.initState();
    loadAndMarkRead();
  }

  // Loads my last 50 notifications, then marks them all read. The list
  // keeps showing which ones were new when the screen opened.
  Future<void> loadAndMarkRead() async {
    final myId = _db.auth.currentUser!.id;
    try {
      final rows = await _db
          .from('notifications')
          .select(notificationColumns)
          .eq('user_id', myId)
          .order('id', ascending: false)
          .limit(50);
      if (!mounted) return;
      setState(() => _rows = rows);
      await _db
          .from('notifications')
          .update({'is_read': true})
          .eq('user_id', myId)
          .eq('is_read', false);
      unreadCount.value = 0;
    } catch (_) {
      if (!mounted) return;
      setState(() => _rows = []);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('التنبيهات')),
      body: notificationsList(),
    );
  }

  // The list, or the spinner / empty state.
  Widget notificationsList() {
    final rows = _rows;
    if (rows == null) return const Center(child: CircularProgressIndicator());
    if (rows.isEmpty) return const EmptyState(text: 'لا توجد تنبيهات');
    return ListView(children: [for (final row in rows) notificationTile(row)]);
  }

  // One message: an icon for its kind, the text, the time, and a dot
  // when it's new. Tapping opens that order in "الطلبات".
  Widget notificationTile(Map row) {
    final theme = Theme.of(context);
    final isNew = row['is_read'] == false;
    return ListTile(
      leading: Icon(iconOf(row['kind']), color: theme.colorScheme.primary),
      title: Text(
        textOf(row),
        style: TextStyle(fontWeight: isNew ? FontWeight.bold : null),
      ),
      subtitle: Text(timeAgo(row['created_at'])),
      trailing: isNew
          ? Icon(Icons.circle, size: 8, color: theme.colorScheme.primary)
          : null,
      onTap: () {
        Navigator.pop(context);
        showOrder(row['orders']['id']);
      },
    );
  }

  // The icon for each kind of step.
  IconData iconOf(String kind) {
    switch (kind) {
      case 'placed':
        return Icons.send;
      case 'accepted':
        return Icons.check_circle;
      case 'paid':
        return Icons.payments;
      case 'done':
        return Icons.task_alt;
      case 'expired':
        return Icons.timer_off;
      default: // rejected, cancelled
        return Icons.cancel;
    }
  }
}
