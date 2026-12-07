import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:geo_ad/stores/ad_details_screen.dart';
import 'package:geo_ad/shared/ad_row.dart';
import 'package:geo_ad/map/branch_sheet.dart';
import 'package:geo_ad/shared/branch_status.dart';
import 'package:geo_ad/messages/chat_screen.dart';
import 'package:geo_ad/home_screen.dart';
import 'package:geo_ad/orders/order_screen.dart';
import 'package:geo_ad/orders/order_status.dart';
import 'package:geo_ad/seller/my_spot.dart';
import 'package:geo_ad/stores/store_rating_card.dart';

// The full store page for one branch: the same header as the sheet, the
// address, the store's ratings, every active offer here (no filters), then the opening hours
// for a fixed branch. Uses the data the map already loaded.
class StoreScreen extends StatelessWidget {
  const StoreScreen({
    super.key,
    required this.branch,
    required this.myPosition,
  });

  final Map branch;
  final LatLng? myPosition; // null = location off, so no distance

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final myId = Supabase.instance.client.auth.currentUser!.id;
    final address = branch['address'] as String?;
    final ads = [
      for (final ad in branch['ads'])
        if (ad['is_active'] == true) ad,
    ];
    return Scaffold(
      appBar: AppBar(title: Text(branch['stores']?['business_name'] ?? '')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          BranchHeader(branch: branch, myPosition: myPosition),
          // An individual's place is already in the header ("في: …").
          if (!isIndividualSpot(branch) &&
              address != null &&
              address.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(address),
          ],
          const SizedBox(height: 24),
          Text('التقييمات', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          StoreRatingCard(storeId: branch['owner']),
          const SizedBox(height: 24),
          Text(
            'العروض (${arabicDigits('${ads.length}')})',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          for (final ad in ads)
            AdRow(
              ad: ad,
              products: ad['products'],
              onTap: () => openAd(context, ad),
            ),
          if (branch['type'] == 'fixed') ...[
            const SizedBox(height: 24),
            Text('أوقات العمل', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            for (var day = 0; day < 7; day++) hoursLine(context, day),
          ],
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // not on my own store
              if (branch['owner'] != myId) ...[
                MessageStoreButton(branch: branch),
                const SizedBox(height: 8),
              ],
              // a store only sells, so it gets no order button
              FutureBuilder<bool>(
                future: isStore(),
                builder: (context, snapshot) {
                  if (snapshot.data != false) return const SizedBox.shrink();
                  return FilledButton.icon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                    ),
                    icon: const Icon(Icons.shopping_bag),
                    label: Text(
                      isIndividualSpot(branch)
                          ? 'اطلب الآن'
                          : 'اطلب من هذا الفرع',
                    ),
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => OrderScreen(branch: branch),
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  // Opens the offer details page; back returns to this page.
  void openAd(BuildContext context, Map ad) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AdDetailsScreen(ad: ad, branch: branch),
      ),
    );
  }

  // One day's line: "الأحد      ١٠:٠٠ ص – ١١:٠٠ م" or "مغلق".
  Widget hoursLine(BuildContext context, int day) {
    final hours = branch['branch_hours'] as List;
    final rows = [
      for (final row in hours)
        if (row['day_of_week'] == day) row,
    ];
    final String text;
    if (rows.isEmpty) {
      text = 'مغلق';
    } else {
      final opens = parseTime(rows.first['opens_at']).format(context);
      final closes = parseTime(rows.first['closes_at']).format(context);
      text = arabicDigits('$opens – $closes'); // "١٠:٠٠ ص – ١١:٠٠ م"
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(width: 96, child: Text(dayNames[day])),
          Text(text),
        ],
      ),
    );
  }
}

// "راسل المتجر": opens my chat with this store, the existing one if there
// is one (even a blocked one), else an empty chat for my first message.
// It is off with a spinner while it looks, so a double tap opens one chat.
class MessageStoreButton extends StatefulWidget {
  const MessageStoreButton({
    super.key,
    required this.branch,
    this.fromOrder = false,
  });

  final Map branch;
  // On an order card: an existing chat opens in "الرسائل".
  final bool fromOrder;

  @override
  State<MessageStoreButton> createState() => _MessageStoreButtonState();
}

class _MessageStoreButtonState extends State<MessageStoreButton> {
  final _db = Supabase.instance.client;
  bool _loading = false;

  // Looks for my chat with this store, then opens the chat screen.
  Future<void> openChat() async {
    setState(() => _loading = true);
    Map? chat;
    try {
      // who answers this branch: the account with the branch's number,
      // else the store owner (the database decides, see branch_runner)
      final seller = await _db.rpc(
        'branch_runner',
        params: {'p_branch': widget.branch['id']},
      );
      chat = await _db
          .from('chats')
          .select()
          .eq('seller', seller)
          .eq('customer', _db.auth.currentUser!.id)
          .maybeSingle();
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(errorText(e))));
      return;
    }
    if (!mounted) return;
    setState(() => _loading = false);
    if (widget.fromOrder && chat != null) {
      showChat(chat); // the same chat as in "الرسائل"
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ChatScreen(
          chatId: chat?['id'],
          branchId: widget.branch['id'],
          otherName: widget.branch['stores']?['business_name'] ?? 'البائع',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
      icon: _loading
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.chat_bubble_outline),
      label: Text(
        isIndividualSpot(widget.branch) ? 'راسل البائع' : 'راسل المتجر',
      ),
      onPressed: _loading ? null : openChat,
    );
  }
}
