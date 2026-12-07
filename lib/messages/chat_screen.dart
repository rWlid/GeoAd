import 'dart:async';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:geo_ad/messages/chat_widgets.dart';
import 'package:geo_ad/home_screen.dart';
import 'package:geo_ad/orders/order_status.dart';

// One chat. With no chatId yet, it is empty and my first message starts
// the chat as a request to the store. Reloads quietly every 3 seconds.
class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.chatId,
    this.branchId,
    required this.otherName,
  });

  final int? chatId; // null = no chat with this store yet
  final int? branchId; // the branch I message from, to start a new chat
  final String otherName;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _db = Supabase.instance.client;
  final _myId = Supabase.instance.client.auth.currentUser!.id;
  final _text = TextEditingController();
  final _scroll = ScrollController();
  int? _chatId;
  Map? _chat; // the chat row; null = not loaded or not started yet
  List _messages = []; // newest first (the list is drawn upside down)
  bool _busy = false; // a database call is running: buttons are off
  Timer? _reloadTimer;

  @override
  void initState() {
    super.initState();
    _chatId = widget.chatId;
    loadChat();
    _reloadTimer = Timer.periodic(
      const Duration(seconds: 3),
      (_) => loadChat(),
    );
  }

  @override
  void dispose() {
    _reloadTimer?.cancel();
    openChatId.value = null;
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  // Loads the chat row and its messages, and marks the other side's new
  // messages read. If the chat is gone (deleted by the other side),
  // closes the screen and says so.
  Future<void> loadChat() async {
    openChatId.value = _chatId; // no banner for the chat I am looking at
    // Opened from a store or an order with no chat yet: the seller may have
    // started one meanwhile, so look for it and show it.
    if (_chatId == null) await findChat();
    if (_chatId == null) return;
    try {
      final chat = await _db
          .from('chats')
          .select()
          .eq('id', _chatId!)
          .maybeSingle();
      final messages = await _db
          .from('messages')
          .select()
          .eq('chat_id', _chatId!)
          .order('id', ascending: false);
      if (!mounted) return;
      if (chat == null) {
        _reloadTimer?.cancel();
        Navigator.pop(context);
        showMessage(context, 'حُذفت المحادثة');
        return;
      }
      setState(() {
        _chat = chat;
        _messages = messages;
      });
      for (final message in messages) {
        if (message['sender'] != _myId && message['is_read'] == false) {
          await _db.rpc('mark_chat_read', params: {'p_chat': _chatId});
          break; // one call marks them all
        }
      }
    } catch (_) {
      // No connection: the next reload tries again.
    }
  }

  // My chat with whoever runs this branch, if there is one already.
  Future<void> findChat() async {
    if (widget.branchId == null) return;
    try {
      final seller = await _db.rpc(
        'branch_runner',
        params: {'p_branch': widget.branchId},
      );
      final chat = await _db
          .from('chats')
          .select('id')
          .eq('seller', seller)
          .eq('customer', _myId)
          .maybeSingle();
      if (chat != null) _chatId = chat['id'] as int;
    } catch (_) {
      // No connection: the next reload tries again.
    }
  }

  // Sends what I typed. The first message starts the chat (a request).
  Future<void> send() async {
    setState(() => _busy = true);
    try {
      if (_chatId == null) await findChat();
      if (_chatId == null) {
        _chatId = await _db.rpc(
          'start_chat',
          params: {'p_branch': widget.branchId, 'p_body': _text.text},
        );
      } else {
        await _db.rpc(
          'send_message',
          params: {'p_chat': _chatId, 'p_body': _text.text},
        );
      }
      _text.clear();
      await loadChat();
      if (!mounted) return;
      _scroll.jumpTo(0); // 0 = the bottom of the upside-down list
    } catch (e) {
      if (!mounted) return;
      showMessage(context, errorText(e));
    }
    setState(() => _busy = false);
  }

  // Sends a picture: asks gallery or camera, makes it small, uploads it to
  // my chat folder, then sends it as a message. Only in a started chat.
  Future<void> sendPhoto() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library),
              title: const Text('اختيار من الاستوديو'),
              onTap: () => Navigator.pop(context, ImageSource.gallery),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera),
              title: const Text('التقاط صورة'),
              onTap: () => Navigator.pop(context, ImageSource.camera),
            ),
          ],
        ),
      ),
    );
    if (source == null) return;
    final file = await ImagePicker().pickImage(
      source: source,
      maxWidth: 1200,
      imageQuality: 75,
    );
    if (file == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final path = '$_myId/chat/${DateTime.now().millisecondsSinceEpoch}.jpg';
      await _db.storage
          .from('images')
          .uploadBinary(path, await file.readAsBytes());
      await _db.rpc('send_image', params: {'p_chat': _chatId, 'p_path': path});
      await loadChat();
      if (mounted) _scroll.jumpTo(0);
    } catch (e) {
      if (mounted) showMessage(context, errorText(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  // Seller: accepts the request (buttons off meanwhile), then reloads.
  Future<void> onAccept() async {
    setState(() => _busy = true);
    await acceptChat(context, _chatId!);
    await loadChat();
    if (!mounted) return;
    setState(() => _busy = false);
  }

  // Deletes the chat for both (after a yes) and closes this screen.
  Future<void> onDelete() async {
    final deleted = await deleteChat(context, _chatId!);
    if (!mounted || !deleted) return;
    Navigator.pop(context);
  }

  // Blocks (after a yes) or unblocks the chat (buttons off meanwhile),
  // then reloads.
  Future<void> onBlock(bool block) async {
    setState(() => _busy = true);
    await setChatBlocked(context, _chatId!, block);
    await loadChat();
    if (!mounted) return;
    setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.otherName, overflow: TextOverflow.ellipsis),
        actions: [if (_chat != null) chatMenu(_chat!)],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                controller: _scroll,
                reverse: true, // newest at the bottom, opens at the bottom
                padding: const EdgeInsets.all(16),
                children: [
                  for (final message in _messages)
                    ChatBubble(
                      message: message,
                      isMine: message['sender'] == _myId,
                    ),
                ],
              ),
            ),
            bottomBar(),
          ],
        ),
      ),
    );
  }

  // Mutes or unmutes this chat for me (buttons off meanwhile).
  Future<void> onMute() async {
    setState(() => _busy = true);
    final mute = !isMuted(_chat!);
    final done = await callChatFunction(context, 'set_chat_muted', {
      'p_chat': _chatId,
      'p_mute': mute,
    });
    if (!mounted) return;
    if (done) showMessage(context, mute ? 'تم كتم المحادثة' : 'تم إلغاء الكتم');
    await loadChat();
    if (!mounted) return;
    setState(() => _busy = false);
  }

  // The ⋮ menu: "كتم", "حظر" and "حذف المحادثة", or "كتم" and "إلغاء
  // الحظر" for the one who blocked. Hidden for the other side of a
  // blocked chat.
  Widget chatMenu(Map chat) {
    final blocked = chat['status'] == 'blocked';
    final iBlocked = chat['blocked_by'] == _myId;
    if (blocked && !iBlocked) return const SizedBox.shrink();
    return PopupMenuButton<String>(
      enabled: !_busy,
      onSelected: (choice) {
        if (choice == 'block') onBlock(true);
        if (choice == 'unblock') onBlock(false);
        if (choice == 'delete') onDelete();
        if (choice == 'mute') onMute();
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          value: 'mute',
          child: Text(isMuted(chat) ? 'إلغاء الكتم' : 'كتم'),
        ),
        if (blocked)
          const PopupMenuItem(value: 'unblock', child: Text('إلغاء الحظر')),
        if (!blocked) const PopupMenuItem(value: 'block', child: Text('حظر')),
        if (!blocked)
          const PopupMenuItem(value: 'delete', child: Text('حذف المحادثة')),
      ],
    );
  }

  // Under the messages: the input, or what replaces it.
  Widget bottomBar() {
    final chat = _chat;
    if (_chatId != null && chat == null) return const SizedBox.shrink();
    if (chat == null) return messageInput(); // a new chat
    if (chat['status'] == 'blocked' && chat['blocked_by'] == _myId) {
      return InfoLine(
        text: 'قمت بحظر هذه المحادثة',
        button: TextButton(
          onPressed: _busy ? null : () => onBlock(false),
          child: const Text('إلغاء الحظر'),
        ),
      );
    }
    if (chat['status'] == 'blocked') {
      return const InfoLine(text: 'لا يمكنك الرد على هذه المحادثة');
    }
    if (chat['status'] == 'request' && chat['seller'] == _myId) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: RequestButtons(
          onAccept: _busy ? null : onAccept,
          onDelete: _busy ? null : onDelete,
        ),
      );
    }
    if (chat['status'] == 'request') {
      return const InfoLine(text: 'بانتظار قبول البائع');
    }
    return messageInput();
  }

  // The photo button (once the chat started), the text field and the send
  // button (a spinner while sending).
  Widget messageInput() {
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(8, 8, 8, 8),
      child: Row(
        children: [
          if (_chatId != null)
            IconButton(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              icon: const Icon(Icons.add_photo_alternate_outlined),
              tooltip: 'إرسال صورة',
              onPressed: _busy ? null : sendPhoto,
            ),
          Expanded(
            child: TextField(
              controller: _text,
              minLines: 1,
              maxLines: 4,
              maxLength: 500,
              decoration: const InputDecoration(
                hintText: 'اكتب رسالة',
                counterText: '', // no "0/500" under the field
              ),
              onChanged: (_) => setState(() {}), // turns the button on/off
            ),
          ),
          IconButton(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            icon: _busy
                ? const SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.send),
            onPressed: _busy || _text.text.trim().isEmpty ? null : send,
          ),
        ],
      ),
    );
  }
}
