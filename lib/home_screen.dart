import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:geo_ad/shared/branch_runner.dart';
import 'package:geo_ad/shared/branch_status.dart';
import 'package:geo_ad/messages/chat_screen.dart';
import 'package:geo_ad/messages/chat_widgets.dart';
import 'package:geo_ad/messages/chats_screen.dart';
import 'package:geo_ad/account/my_account_screen.dart';
import 'package:geo_ad/map/map_screen.dart';
import 'package:geo_ad/seller/my_ads_screen.dart';
import 'package:geo_ad/orders/notifications_screen.dart';
import 'package:geo_ad/orders/orders_screen.dart';

// The open tab. Kept here (not inside the widget) so other screens can
// switch tabs, e.g. the order screen opens "الطلبات" after placing.
final homeTab = ValueNotifier<int>(1);
const ordersTab = 2;
const messagesTab = 3;

// How many notifications I haven't read: the red badge on "الطلبات" and
// on the bell. The notifications screen sets it to 0.
final unreadCount = ValueNotifier<int>(0);

// The order to show in "الطلبات" (from the banner or a notification).
// The orders screen opens that order's box, then sets it back to null.
final openOrderId = ValueNotifier<int?>(null);

// How many chats have new messages for me: the red badge on "الرسائل".
final unreadChats = ValueNotifier<int>(0);

// The chat on screen now (set by the chat screen): no banner for it.
final openChatId = ValueNotifier<int?>(null);

// The chat to open in "الرسائل" (from an order's chat button). The
// chats screen opens it, then sets it back to null.
final openChatRequest = ValueNotifier<Map?>(null);

// Moves to "الرسائل" and opens this chat there.
void showChat(Map chat) {
  homeTab.value = messagesTab;
  openChatRequest.value = chat;
}

// Opens "الطلبات" on one order.
void showOrder(int orderId) {
  homeTab.value = ordersTab;
  openOrderId.value = orderId;
}

// The five tabs (the map opens first). Every 5 seconds it checks my
// unread notifications and messages: it updates the badges, and a new
// one pops up as a short banner at the top, whatever tab is open. It
// also signs me out if the admin blocked me.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _db = Supabase.instance.client;
  int? _lastId; // the newest notification already seen; null = first check
  int? _lastMessageId; // the same for messages (0 = none unread)
  String? _bannerText; // null = no banner
  VoidCallback? _bannerAction; // what "عرض" does
  Timer? _checkTimer;
  Timer? _bannerTimer; // hides the banner after 5 seconds

  // A branch's number: no "إعلاناتي" tab (see isBranchRunner).
  bool _runner = false;

  Future<void> checkRunner() async {
    try {
      final runner = await isBranchRunner();
      if (!mounted || !runner) return;
      setState(() => _runner = true);
      if (homeTab.value > messagesTab) homeTab.value = 1;
    } catch (_) {
      // No connection: the tab stays; selling still needs a store or a spot.
    }
  }

  @override
  void initState() {
    super.initState();
    checkRunner();
    checkNotifications();
    checkMessages();
    _checkTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      checkNotifications();
      checkMessages();
      checkBlocked();
    });
  }

  @override
  void dispose() {
    _checkTimer?.cancel();
    _bannerTimer?.cancel();
    super.dispose();
  }

  // Did the admin block me? Then sign out; the gate in main.dart shows
  // the blocked screen when I sign in again.
  Future<void> checkBlocked() async {
    try {
      final row = await _db
          .from('blocked_users')
          .select('user_id')
          .eq('user_id', _db.auth.currentUser!.id)
          .maybeSingle();
      if (row != null) await _db.auth.signOut();
    } catch (_) {
      // No connection: the next check tries again.
    }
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
      if (rows.isEmpty) {
        _lastId ??= 0; // first check done, nothing unread
        return;
      }
      final newest = rows.first;
      if (_lastId != null && newest['id'] > _lastId) {
        showBanner(textOf(newest), () => showOrder(newest['orders']['id']));
      }
      if (_lastId == null || newest['id'] > _lastId) _lastId = newest['id'];
    } catch (_) {
      // No connection: the next check tries again.
    }
  }

  // Loads the unread messages sent to me, newest first (not in muted
  // or blocked chats). The badge counts their chats. On the first check nothing pops up; after that, a newer
  // one shows as the banner, unless that chat is open on screen.
  Future<void> checkMessages() async {
    try {
      final allRows = await _db
          .from('messages')
          .select('id, chat_id, kind, body, chats(*)')
          .eq('is_read', false)
          .neq('sender', _db.auth.currentUser!.id)
          .order('id', ascending: false);
      if (!mounted) return;
      // Muted and blocked chats: no badge and no banner.
      final rows = [
        for (final row in allRows)
          if (!isMuted(row['chats']) && row['chats']['status'] != 'blocked')
            row,
      ];
      final chatIds = <dynamic>{};
      for (final row in rows) {
        chatIds.add(row['chat_id']);
      }
      unreadChats.value = chatIds.length;
      if (rows.isEmpty) {
        _lastMessageId ??= 0; // first check done, nothing unread
        return;
      }
      final newest = rows.first;
      final isNewer = _lastMessageId != null && newest['id'] > _lastMessageId;
      if (isNewer && newest['chat_id'] != openChatId.value) {
        showBanner(messageText(newest), () => openChat(newest['chats']));
      }
      if (_lastMessageId == null || newest['id'] > _lastMessageId) {
        _lastMessageId = newest['id'];
      }
    } catch (_) {
      // No connection: the next check tries again.
    }
  }

  // The banner text for a new message: an accept, a request, or
  // "name: the first 40 characters".
  String messageText(Map message) {
    final chat = message['chats'];
    if (message['kind'] == 'accepted') {
      return 'قبل ${chat['store_name']} طلب المراسلة';
    }
    if (chat['status'] == 'request') return 'مشتري أرسل لك طلب مراسلة';
    final name = chatName(chat);
    String body = message['kind'] == 'image' ? 'صورة' : message['body'];
    if (body.length > 40) body = '${body.substring(0, 40)}…';
    return '$name: $body';
  }

  // Opens one chat on top of the tabs (from the banner).
  void openChat(Map chat) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ChatScreen(
          chatId: chat['id'],
          otherName: chatName(chat),
        ),
      ),
    );
  }

  // Shows the banner for 5 seconds (or until swiped up). [action] is
  // what "عرض" does.
  void showBanner(String text, VoidCallback action) {
    setState(() {
      _bannerText = text;
      _bannerAction = action;
    });
    _bannerTimer?.cancel();
    _bannerTimer = Timer(
      const Duration(seconds: 5),
      () => setState(() => _bannerText = null),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([homeTab, unreadCount, unreadChats]),
      builder: (context, _) => Scaffold(
        body: Stack(
          children: [
            IndexedStack(
              index: homeTab.value,
              children: [
                const AccountScreen(),
                const MapScreen(),
                const OrdersScreen(),
                const ChatsScreen(),
                if (!_runner) const MyAdsScreen(),
              ],
            ),
            if (_bannerText != null) banner(),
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
            NavigationDestination(
              icon: Badge(
                isLabelVisible: unreadChats.value > 0,
                label: Text(arabicDigits('${unreadChats.value}')),
                child: const Icon(Icons.chat_bubble_outline),
              ),
              label: 'الرسائل',
            ),
            if (!_runner)
              const NavigationDestination(
                icon: Icon(Icons.campaign),
                label: 'إعلاناتي',
              ),
          ],
        ),
      ),
    );
  }

  // The banner at the top: the text and "عرض", which opens that order or
  // chat. Swiping it up closes it.
  Widget banner() {
    return SafeArea(
      child: Dismissible(
        key: ValueKey(_bannerText),
        direction: DismissDirection.up,
        onDismissed: (_) => setState(() => _bannerText = null),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Card(
            elevation: 6,
            child: ListTile(
              leading: const Icon(Icons.notifications),
              title: Text(_bannerText!),
              trailing: TextButton(
                onPressed: () {
                  setState(() => _bannerText = null);
                  _bannerAction!();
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
