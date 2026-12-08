import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:geo_ad/shared/branch_status.dart';
import 'package:geo_ad/orders/order_status.dart';
import 'package:geo_ad/shared/ad_row.dart';

// Small pieces shared by the chat list and the chat screen.

// The other side's name in a chat: the store's name if I am the
// customer, the customer's name if I am the seller.
String chatName(Map chat) {
  final myId = Supabase.instance.client.auth.currentUser!.id;
  return chat['customer'] == myId ? chat['store_name'] : chat['customer_name'];
}

// True when I muted this chat: no banner and no badge for it.
bool isMuted(Map chat) {
  final myId = Supabase.instance.client.auth.currentUser!.id;
  if (chat['customer'] == myId) return chat['customer_muted'] == true;
  return chat['seller_muted'] == true;
}

// A short line at the bottom of the screen.
void showMessage(BuildContext context, String text) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
}

// Asks a yes/no question before deleting or blocking. True = yes.
Future<bool> askFirst(BuildContext context, String title, String text) async {
  final yes = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Text(text),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('إلغاء'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: const Text('نعم'),
        ),
      ],
    ),
  );
  return yes == true;
}

// Calls one chat function in the database. If it fails, shows the
// Arabic error line. True = it worked.
Future<bool> callChatFunction(
  BuildContext context,
  String function,
  Map<String, dynamic> params,
) async {
  final error = await callOrderFunction(function, params);
  if (error != null && context.mounted) showMessage(context, error);
  return error == null;
}

// Seller: accepts a request. Both sides can write from now on.
Future<bool> acceptChat(BuildContext context, int chatId) {
  return callChatFunction(context, 'accept_chat', {'p_chat': chatId});
}

// Either side: deletes the chat for both, after a yes. True = deleted.
Future<bool> deleteChat(BuildContext context, int chatId) async {
  final yes = await askFirst(context, 'حذف المحادثة؟', 'ستُحذف عند الطرفين');
  if (!yes || !context.mounted) return false;
  return callChatFunction(context, 'delete_chat', {'p_chat': chatId});
}

// Either side blocks (after a yes); only the blocker unblocks.
Future<bool> setChatBlocked(
  BuildContext context,
  int chatId,
  bool block,
) async {
  if (block) {
    final yes = await askFirst(
      context,
      'حظر هذه المحادثة؟',
      'لن تصلك رسائل منها',
    );
    if (!yes || !context.mounted) return false;
  }
  return callChatFunction(context, 'set_chat_blocked', {
    'p_chat': chatId,
    'p_block': block,
  });
}

// One message as a bubble: mine on the right (the start side in Arabic)
// in the main color, theirs on the left in a grey surface color, with
// the time under it. The "accepted" event is one centered grey line.
class ChatBubble extends StatelessWidget {
  const ChatBubble({super.key, required this.message, required this.isMine});

  final Map message;
  final bool isMine;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    if (message['kind'] == 'accepted') {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(
          // the seller sent it, so for the seller it is "mine"
          isMine
              ? 'قبلت طلب المراسلة'
              : 'قبل البائع طلبك، يمكنكما المراسلة الآن',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
        ),
      );
    }
    final isImage = message['kind'] == 'image';
    final time = TimeOfDay.fromDateTime(
      DateTime.parse(message['created_at']).toLocal(),
    ).format(context);
    return Align(
      alignment: isMine
          ? AlignmentDirectional.centerStart
          : AlignmentDirectional.centerEnd,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.75,
        ),
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: EdgeInsets.all(isImage ? 4 : 12),
        decoration: BoxDecoration(
          color: isMine ? colors.primary : colors.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (isImage)
              _ChatPhoto(path: message['body'])
            else
              Text(
                message['body'],
                style: TextStyle(color: isMine ? colors.onPrimary : null),
              ),
            const SizedBox(height: 4),
            Text(
              arabicDigits(time),
              style: TextStyle(
                fontSize: 11,
                color: isMine ? colors.onPrimary : colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// A picture in a chat bubble. Tap to see it full screen, with zoom.
class _ChatPhoto extends StatelessWidget {
  const _ChatPhoto({required this.path});

  final String path;

  @override
  Widget build(BuildContext context) {
    final url = imageUrl(path);
    return GestureDetector(
      onTap: () => showDialog(
        context: context,
        builder: (context) => GestureDetector(
          onTap: () => Navigator.pop(context),
          child: InteractiveViewer(child: Image.network(url)),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Image.network(
          url,
          width: 220,
          height: 220,
          fit: BoxFit.cover,
          loadingBuilder: (context, child, progress) => progress == null
              ? child
              : const SizedBox(
                  width: 220,
                  height: 220,
                  child: Center(child: CircularProgressIndicator()),
                ),
          errorBuilder: (context, error, stack) => const SizedBox(
            width: 220,
            height: 120,
            child: Center(child: Icon(Icons.broken_image_outlined)),
          ),
        ),
      ),
    );
  }
}

// "قبول" (filled) and "حذف" (outlined) side by side: the seller's two
// choices on a request. A null action turns that button off.
class RequestButtons extends StatelessWidget {
  const RequestButtons({
    super.key,
    required this.onAccept,
    required this.onDelete,
  });

  final VoidCallback? onAccept;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
            ),
            onPressed: onAccept,
            child: const Text('قبول'),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
            ),
            onPressed: onDelete,
            child: const Text('حذف'),
          ),
        ),
      ],
    );
  }
}

// One calm grey line in place of the message input, with an optional
// button after it (e.g. "إلغاء الحظر").
class InfoLine extends StatelessWidget {
  const InfoLine({super.key, required this.text, this.button});

  final String text;
  final Widget? button;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Expanded(
            child: Text(text, style: TextStyle(color: color)),
          ),
          button ?? const SizedBox.shrink(), // nothing when no button
        ],
      ),
    );
  }
}
