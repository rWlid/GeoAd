import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'branch_status.dart';
import 'my_account_screen.dart';
import 'map_screen.dart';
import 'my_ads_screen.dart';
import 'notifications_screen.dart';
import 'orders_screen.dart';

// The open tab. Kept here (not inside the widget) so other screens can
// switch tabs, e.g. the order screen opens "الطلبات" after placing.
final homeTab = ValueNotifier<int>(1);
const ordersTab = 2;

// How many notifications I haven't read: the red badge on "الطلبات" and
// on the bell. The notifications screen sets it to 0.
final unreadCount = ValueNotifier<int>(0);

// The order to show in "الطلبات" (from the banner or a notification).
// The orders screen opens that order's box, then sets it back to null.
final openOrderId = ValueNotifier<int?>(null);

// Opens "الطلبات" on one order.
void showOrder(int orderId) {
  homeTab.value = ordersTab;
  openOrderId.value = orderId;
}

// The four tabs (the map opens first). Every 5 seconds it checks my
// unread notifications: it updates the badge, and a new one pops up as
// a short banner at the top, whatever tab is open.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _db = Supabase.instance.client;
  int? _lastId; // the newest notification already seen; null = first check
  Map? _banner; // the notification in the banner; null = no banner
  Timer? _checkTimer;
  Timer? _bannerTimer; // hides the banner after 5 seconds

  @override
  void initState() {
    super.initState();
    checkNotifications();
    _checkTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => checkNotifications(),
    );
  }

  @override
  void dispose() {
    _checkTimer?.cancel();
    _bannerTimer?.cancel();
    super.dispose();
  }

  // Loads my unread notifications, newest first. On the first check
  // nothing pops up; after that, a newer one shows as the banner.
  Future<void> checkNotifications() async {
    try {
      final rows = await _db
          .from('notifications')
          .select(notificationColumns)
          .eq('user_id', _db.auth.currentUser!.id)
          .eq('is_read', false)
          .order('id', ascending: false);
      if (!mounted) return;
      unreadCount.value = rows.length;
      if (rows.isEmpty) return;
      final newest = rows.first;
      if (_lastId != null && newest['id'] > _lastId) showBanner(newest);
      if (_lastId == null || newest['id'] > _lastId) _lastId = newest['id'];
    } catch (_) {
      // No connection: the next check tries again.
    }
  }

  // Shows the banner for 5 seconds (or until swiped up).
  void showBanner(Map notification) {
    setState(() => _banner = notification);
    _bannerTimer?.cancel();
    _bannerTimer = Timer(
      const Duration(seconds: 5),
      () => setState(() => _banner = null),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([homeTab, unreadCount]),
      builder: (context, _) => Scaffold(
        body: Stack(
          children: [
            IndexedStack(
              index: homeTab.value,
              children: const [
                AccountScreen(),
                MapScreen(),
                OrdersScreen(),
                MyAdsScreen(),
              ],
            ),
            if (_banner != null) banner(),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: homeTab.value,
          onDestinationSelected: (i) => homeTab.value = i,
          destinations: [
            const NavigationDestination(
              icon: Icon(Icons.person),
              label: 'حسابي',
            ),
            const NavigationDestination(
              icon: Icon(Icons.map),
              label: 'الخريطة',
            ),
            NavigationDestination(
              icon: Badge(
                isLabelVisible: unreadCount.value > 0,
                label: Text(arabicDigits('${unreadCount.value}')),
                child: const Icon(Icons.receipt_long),
              ),
              label: 'الطلبات',
            ),
            const NavigationDestination(
              icon: Icon(Icons.campaign),
              label: 'إعلاناتي',
            ),
          ],
        ),
      ),
    );
  }

  // The banner at the top: the new step's text and "عرض", which opens
  // that order in "الطلبات". Swiping it up closes it.
  Widget banner() {
    final notification = _banner!;
    return SafeArea(
      child: Dismissible(
        key: ValueKey(notification['id']),
        direction: DismissDirection.up,
        onDismissed: (_) => setState(() => _banner = null),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Card(
            elevation: 6,
            child: ListTile(
              leading: const Icon(Icons.notifications),
              title: Text(textOf(notification)),
              trailing: TextButton(
                onPressed: () {
                  setState(() => _banner = null);
                  showOrder(notification['orders']['id']);
                },
                child: const Text('عرض'),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
