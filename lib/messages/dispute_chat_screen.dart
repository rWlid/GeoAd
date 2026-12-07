import 'dart:async';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:geo_ad/shared/branch_status.dart';
import 'package:geo_ad/messages/chat_widgets.dart';
import 'package:geo_ad/orders/order_status.dart';

// The "محادثة الدعم" button: opens the dispute's support chat. Shown on
// the admin's dispute card and on both sides' order cards.
class SupportChatButton extends StatelessWidget {
  const SupportChatButton({super.key, required this.dispute});

  final Map dispute; // needs id and order_id

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      icon: const Icon(Icons.support_agent),
      label: const Text('محادثة الدعم'),
      onPressed: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => DisputeChatScreen(
            disputeId: dispute['id'],
            orderId: dispute['order_id'],
          ),
        ),
      ),
    );
  }
}

// One thread per dispute between the admin, the order's customer and the
// store owner. Reloads every 5 seconds. Once the dispute is closed, it is
// read only (the database refuses new messages too).
class DisputeChatScreen extends StatefulWidget {
  const DisputeChatScreen({
    super.key,
    required this.disputeId,
    required this.orderId,
  });

  final int disputeId;
  final int orderId; // for the title

  @override
  State<DisputeChatScreen> createState() => _DisputeChatScreenState();
}

class _DisputeChatScreenState extends State<DisputeChatScreen> {
  final _db = Supabase.instance.client;
  final _myId = Supabase.instance.client.auth.currentUser!.id;
  final _text = TextEditingController();
  Map? _dispute; // status, and who the customer and store owner are
  List _messages = []; // newest first (the list is drawn upside down)
  bool _busy = false; // sending now: the button is off
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    loadChat();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => loadChat());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _text.dispose();
    super.dispose();
  }

  // Loads the dispute (is it still open? who is who?) and its messages.
  Future<void> loadChat() async {
    try {
      final dispute = await _db
          .from('disputes')
          .select('status, orders(customer, locations(owner))')
          .eq('id', widget.disputeId)
          .single();
      final messages = await _db
          .from('dispute_messages')
          .select()
          .eq('dispute_id', widget.disputeId)
          .order('id', ascending: false);
      if (!mounted) return;
      setState(() {
        _dispute = dispute;
        _messages = messages;
      });
    } catch (_) {
      // No connection: the next reload tries again.
    }
  }

  // Sends what I typed, then reloads.
  Future<void> send() async {
    setState(() => _busy = true);
    final error = await callOrderFunction('send_dispute_message', {
      'p_dispute': widget.disputeId,
      'p_body': _text.text,
    });
    if (!mounted) return;
    if (error == null) {
      _text.clear();
      await loadChat();
    } else {
      showMessage(context, error);
    }
    if (!mounted) return;
    setState(() => _busy = false);
  }

  // Sends a picture: gallery or camera, made small, uploaded to my
  // dispute folder, then sent as a message (like the normal chat).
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
      final path = '$_myId/dispute/${DateTime.now().millisecondsSinceEpoch}.jpg';
      await _db.storage
          .from('images')
          .uploadBinary(path, await file.readAsBytes());
      await _db.rpc('send_dispute_image', params: {
        'p_dispute': widget.disputeId,
        'p_path': path,
      });
      await loadChat();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  // Who sent a message, from its sender id: "العميل", "المتجر" or else
  // "الإدارة".
  String senderLabel(Map message) {
    final order = _dispute!['orders'];
    if (message['sender'] == order['customer']) return 'العميل';
    if (message['sender'] == order['locations']['owner']) return 'المتجر';
    return 'الإدارة';
  }

  @override
  Widget build(BuildContext context) {
    final dispute = _dispute;
    return Scaffold(
      appBar: AppBar(
        title: Text('محادثة الدعم · طلب ${arabicDigits('${widget.orderId}')}'),
      ),
      body: dispute == null
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Expanded(
                  child: _messages.isEmpty
                      ? const EmptyState(
                          icon: Icons.support_agent,
                          text: 'لا توجد رسائل بعد',
                        )
                      : ListView.builder(
                          reverse: true, // newest at the bottom
                          padding: const EdgeInsets.all(16),
                          itemCount: _messages.length,
                          itemBuilder: (context, i) => messageRow(_messages[i]),
                        ),
                ),
                if (dispute['status'] == 'open')
                  messageInput()
                else
                  const InfoLine(text: 'أُغلق النزاع، المحادثة للقراءة فقط'),
              ],
            ),
    );
  }

  // My message as a bubble; someone else's with a small grey label above
  // saying who sent it.
  Widget messageRow(Map message) {
    if (message['sender'] == _myId) {
      return ChatBubble(message: message, isMine: true);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end, // their side
      children: [
        Text(
          senderLabel(message),
          style: TextStyle(
            fontSize: 12,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        ChatBubble(message: message, isMine: false),
      ],
    );
  }

  // The text field and the send button (a spinner while sending), the
  // same as in the normal chat.
  Widget messageInput() {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 8, 8),
        child: Row(
          children: [
            IconButton(
              icon: const Icon(Icons.photo_camera_outlined),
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
      ),
    );
  }
}
