import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:geo_ad/shared/branch_status.dart';
import 'package:geo_ad/messages/chat_screen.dart';
import 'package:geo_ad/messages/chat_widgets.dart';
import 'package:geo_ad/home_screen.dart';
import 'package:geo_ad/orders/notifications_screen.dart';
import 'package:geo_ad/orders/order_status.dart';

// The "الرسائل" tab: for a store, the requests waiting at the top
// ("طلبات المراسلة"), then my chats, newest activity first. Reloads when I
// open the tab, then quietly every 5 seconds while it is open.
class ChatsScreen extends StatefulWidget {
  const ChatsScreen({super.key});

  @override
  State<ChatsScreen> createState() => _ChatsScreenState();
}

class _ChatsScreenState extends State<ChatsScreen> {
  final _db = Supabase.instance.client;
  List? _chats; // null = still loading
  Map _lastMessage = {}; // chat id → its newest message
  Set _unread = {}; // ids of chats with new messages from the other side
  Map _logos = {}; // store id → logo url
  String? _error; // the Arabic error line when loading failed
  bool _busy = false; // accepting or deleting a request: buttons are off
  Timer? _reloadTimer;

  @override
  void initState() {
    super.initState();
    loadChats();
    _reloadTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => reloadIfOpen(),
    );
    homeTab.addListener(reloadIfOpen);
    openChatRequest.addListener(openRequestedChat);
  }

  // An order asked to open a chat here: open it on top of the list.
  void openRequestedChat() {
    final chat = openChatRequest.value;
    if (chat == null) return;
    openChatRequest.value = null;
    openChat(chat);
  }

  @override
  void dispose() {
    _reloadTimer?.cancel();
    homeTab.removeListener(reloadIfOpen);
    openChatRequest.removeListener(openRequestedChat);
    super.dispose();
  }

  // Reloads only while the "الرسائل" tab is the one on screen.
  void reloadIfOpen() {
    if (homeTab.value == messagesTab) loadChats();
  }

  // Three simple reads: my chats, their messages (the database only
  // returns messages of my chats), and the stores' logos.
  Future<void> loadChats() async {
    try {
      final chats = await _db
          .from('chats')
          .select()
          .order('last_message_at', ascending: false);
      final messages = await _db
          .from('messages')
          .select()
          .order('id', ascending: false);
      final stores = await _db.from('stores').select('id, business_logo');
      // Newest first, so the first message seen for a chat is its last one.
      final myId = _db.auth.currentUser!.id;
      final lastMessage = {};
      final unread = <dynamic>{};
      for (final message in messages) {
        lastMessage.putIfAbsent(message['chat_id'], () => message);
        if (message['sender'] != myId && message['is_read'] == false) {
          unread.add(message['chat_id']);
        }
      }
      final logos = {};
      for (final store in stores) {
        logos[store['id']] = store['business_logo'];
      }
      if (!mounted) return;
      setState(() {
        _chats = chats;
        _lastMessage = lastMessage;
        _unread = unread;
        _logos = logos;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      // Keep the last list; with no list yet, the error line shows.
      setState(() {
        _chats ??= [];
        _error = errorText(e);
      });
    }
  }

  // Opens one chat, then reloads the list when I come back.
  Future<void> openChat(Map chat) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ChatScreen(
          chatId: chat['id'],
          otherName: chatName(chat),
        ),
      ),
    );
    loadChats();
  }

  // Seller: accepts a request from the list (buttons off meanwhile).
  Future<void> onAccept(Map chat) async {
    setState(() => _busy = true);
    await acceptChat(context, chat['id']);
    await loadChats();
    if (!mounted) return;
    setState(() => _busy = false);
  }

  // Seller: deletes (declines) a request from the list, after a yes.
  Future<void> onDelete(Map chat) async {
    setState(() => _busy = true);
    await deleteChat(context, chat['id']);
    await loadChats();
    if (!mounted) return;
    setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الرسائل')),
      body: RefreshIndicator(onRefresh: loadChats, child: chatsList()),
    );
  }

  // The list, or the spinner / empty state.
  Widget chatsList() {
    final chats = _chats;
    if (chats == null) return const Center(child: CircularProgressIndicator());
    if (chats.isEmpty) {
      // A ListView, so pull-to-refresh works on the empty screen too.
      // When loading failed, the error line shows instead.
      return ListView(
        children: [
          const SizedBox(height: 160),
          EmptyState(
            icon: Icons.chat_bubble_outline,
            text:
                _error ??
                'لا توجد رسائل بعد\nراسل أي بائع من صفحته على الخريطة',
          ),
        ],
      );
    }
    // Requests to me (I am the seller) on top, blocked chats at the end.
    final myId = _db.auth.currentUser!.id;
    final requests = [];
    final others = [];
    final blocked = [];
    for (final chat in chats) {
      if (chat['status'] == 'blocked') {
        blocked.add(chat);
      } else if (chat['seller'] == myId && chat['status'] == 'request') {
        requests.add(chat);
      } else {
        others.add(chat);
      }
    }
    return ListView(
      children: [
        if (requests.isNotEmpty) ...[
          sectionTitle(
            'طلبات المراسلة (${arabicDigits('${requests.length}')})',
          ),
          for (final chat in requests) requestTile(chat),
        ],
        if (others.isNotEmpty && (requests.isNotEmpty || blocked.isNotEmpty))
          sectionTitle('المحادثات'),
        for (final chat in others) swipeToDelete(chat),
        // no swipe here: a blocked chat can't be deleted
        if (blocked.isNotEmpty) ...[
          sectionTitle('المحظورة (${arabicDigits('${blocked.length}')})'),
          for (final chat in blocked) chatTile(chat),
        ],
      ],
    );
  }

  // A small title above a section.
  Widget sectionTitle(String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Text(text, style: Theme.of(context).textTheme.titleMedium),
    );
  }

  // One request: the same row as a chat (its message on 2 lines), then
  // "قبول" / "حذف".
  Widget requestTile(Map chat) {
    return Column(
      children: [
        chatTile(chat),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: RequestButtons(
            onAccept: _busy ? null : () => onAccept(chat),
            onDelete: _busy ? null : () => onDelete(chat),
          ),
        ),
      ],
    );
  }

  // A chat row that deletes the chat when swiped from right to left
  // (after a yes).
  Widget swipeToDelete(Map chat) {
    final colors = Theme.of(context).colorScheme;
    return Dismissible(
      key: ValueKey(chat['id']),
      direction: DismissDirection.startToEnd, // in Arabic: right to left
      background: Container(
        color: colors.error,
        alignment: AlignmentDirectional.centerStart,
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Icon(Icons.delete, color: colors.onError),
      ),
      confirmDismiss: (_) => deleteChat(context, chat['id']),
      onDismissed: (_) {
        setState(() => _chats!.remove(chat)); // gone from the list now
        showMessage(context, 'تم حذف المحادثة');
        loadChats();
      },
      child: chatTile(chat),
    );
  }

  // One chat: the other side's picture and name, the last message,
  // the time, a grey status word when my request is waiting, and a
  // dot (with bold text) when it has new messages.
  Widget chatTile(Map chat) {
    final myId = _db.auth.currentUser!.id;
    final iAmCustomer = chat['customer'] == myId;
    final String name = chatName(chat);
    final logo = iAmCustomer ? _logos[chat['seller']] : null;
    final last = _lastMessage[chat['id']];
    final isNew = _unread.contains(chat['id']); // bold with a dot
    var lastText = '';
    if (last != null && last['kind'] == 'accepted') {
      lastText = 'تم قبول طلب المراسلة';
    } else if (last != null) {
      // a picture's body is its path, so show "صورة" instead
      final body = last['kind'] == 'image' ? 'صورة' : last['body'];
      lastText = last['sender'] == myId ? 'أنت: $body' : body;
    }
    var status = '';
    if (chat['status'] == 'request' && iAmCustomer) status = 'بانتظار القبول';
    final colors = Theme.of(context).colorScheme;
    final grey = TextStyle(fontSize: 12, color: colors.onSurfaceVariant);
    final bold = TextStyle(fontWeight: isNew ? FontWeight.bold : null);
    return ListTile(
      leading: CircleAvatar(
        backgroundImage: logo != null ? NetworkImage(logo) : null,
        child: logo == null ? Text(name.characters.first) : null,
      ),
      title: Text(
        name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: bold,
      ),
      subtitle: Text(
        lastText,
        maxLines: chat['status'] == 'request' ? 2 : 1,
        overflow: TextOverflow.ellipsis,
        style: bold,
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isMuted(chat))
                Icon(Icons.notifications_off, size: 14, color: grey.color),
              Text(timeAgo(chat['last_message_at']), style: grey),
            ],
          ),
          if (status != '') Text(status, style: grey),
          if (isNew) Icon(Icons.circle, size: 8, color: colors.primary),
        ],
      ),
      onTap: () => openChat(chat),
    );
  }
}
