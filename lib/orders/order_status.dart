import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:geo_ad/shared/ad_row.dart';
import 'package:geo_ad/shared/branch_status.dart';

// Everything about an order's state in one place: its Arabic label, how
// much time is left, and the Arabic line for each database error.

// The status as the customer sees it. A pending or accepted order whose
// deadline has passed shows as expired right away, even before the
// database's clock job (every 30 seconds) closes it.
String currentStatus(Map order) {
  final left = timeLeft(order);
  if (left != null && left <= Duration.zero) return 'expired';
  return order['status'];
}

// The Arabic label the customer sees for each status.
String customerStatusText(String status) {
  switch (status) {
    case 'pending':
      return 'بانتظار قبول البائع';
    case 'accepted':
      return 'تم القبول، ادفع الآن';
    case 'paid':
      return 'مدفوع، المبلغ محجوز';
    case 'done':
      return 'تم الاستلام';
    case 'rejected':
      return 'رفض البائع الطلب';
    case 'cancelled':
      return 'ملغي';
    default:
      return 'انتهت المهلة';
  }
}

// The status as the seller sees it on an incoming order. [byAdmin]: the
// admin refunded the order in a dispute, so the customer didn't cancel.
String sellerStatusText(String status, {bool byAdmin = false}) {
  switch (status) {
    case 'pending':
      return 'طلب جديد';
    case 'accepted':
      return 'بانتظار دفع العميل';
    case 'paid':
      return 'المبلغ محجوز، يُحوَّل لك بعد التسليم';
    case 'done':
      return 'تم التسليم والتحويل';
    case 'rejected':
      return 'رفضت الطلب';
    case 'cancelled':
      return byAdmin ? 'ألغت الإدارة الطلب' : 'ألغى العميل الطلب';
    default:
      return 'انتهت المهلة';
  }
}

// Why an order ended without pickup, in one line, or null. An expired
// order with no pay_by: the seller didn't accept in time; with pay_by:
// the customer didn't pay in time. A cancelled one: the customer's note.
String? endReason(Map order, String status, bool isSeller) {
  if (status == 'expired' && order['pay_by'] == null) {
    return isSeller
        ? 'لم تقبل الطلب خلال ٥ دقائق'
        : 'لم يقبل البائع الطلب خلال ٥ دقائق';
  }
  if (status == 'expired') {
    return isSeller
        ? 'لم يدفع العميل خلال ٥ دقائق'
        : 'لم يتم الدفع خلال ٥ دقائق';
  }
  if (status == 'cancelled' && order['cancel_note'] != null) {
    return 'سبب الإلغاء: ${order['cancel_note']}';
  }
  return null;
}

// The seller's five boxes: key, title, and the line when it's empty.
const sellerBoxes = [
  ['new', 'جديدة', 'لا توجد طلبات جديدة'],
  ['to_pay', 'بانتظار الدفع', 'لا توجد طلبات بانتظار الدفع'],
  ['to_hand', 'بانتظار التسليم', 'لا توجد طلبات بانتظار التسليم'],
  ['done', 'مكتملة', 'لا توجد طلبات مكتملة'],
  ['ended', 'ملغاة ومنتهية', 'لا توجد طلبات ملغاة أو منتهية'],
];

// Which box an order is in, by its current status.
String boxOf(Map order) {
  switch (currentStatus(order)) {
    case 'pending':
      return 'new';
    case 'accepted':
      return 'to_pay';
    case 'paid':
      return 'to_hand';
    case 'done':
      return 'done';
    default:
      return 'ended'; // rejected, cancelled, expired
  }
}

// Time until the order's deadline: the seller's 5 minutes to accept, or
// the customer's 5 minutes to pay. null = no deadline now.
Duration? timeLeft(Map order) {
  String? deadline;
  if (order['status'] == 'pending') deadline = order['accept_by'];
  if (order['status'] == 'accepted') deadline = order['pay_by'];
  if (deadline == null) return null;
  return DateTime.parse(deadline).difference(DateTime.now());
}

// A duration as "٤:٣٢" (minutes:seconds, Arabic digits).
String clockText(Duration left) {
  final minutes = left.inMinutes;
  final seconds = (left.inSeconds % 60).toString().padLeft(2, '0');
  return arabicDigits('$minutes:$seconds');
}

// "باقي ٤:٣٢ لقبول المتجر" / "باقي ٢:١٠ للدفع", in the error color in
// the last minute. [acceptWords] differ: the customer waits "لقبول
// المتجر", the seller has "للقبول". Shows nothing when there's no deadline.
class CountdownLine extends StatelessWidget {
  const CountdownLine({
    super.key,
    required this.order,
    required this.acceptWords,
  });

  final Map order;
  final String acceptWords;

  @override
  Widget build(BuildContext context) {
    final left = timeLeft(order);
    if (left == null || left <= Duration.zero) return const SizedBox.shrink();
    final forWhat = order['status'] == 'pending' ? acceptWords : 'للدفع';
    final lastMinute = left < const Duration(minutes: 1);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(
        'باقي ${clockText(left)} $forWhat',
        style: TextStyle(
          color: lastMinute ? Theme.of(context).colorScheme.error : null,
        ),
      ),
    );
  }
}

// Calls one of the order functions in the database. Returns null when
// it worked, or the Arabic error line when it didn't. After 15 seconds
// with no answer it gives up, so a spinner never turns forever (a
// timeout isn't a database error, so errorText says "تعذّر الاتصال").
Future<String?> callOrderFunction(
  String function,
  Map<String, dynamic> params,
) async {
  try {
    await Supabase.instance.client
        .rpc(function, params: params)
        .timeout(const Duration(seconds: 15));
    return null;
  } catch (e) {
    return errorText(e);
  }
}

// The sum of the totals of the orders whose money is in [escrow]. The
// seller's balance is not stored anywhere: 'released' = my balance,
// 'held' = still held for me until handover.
num escrowSum(List orders, String escrow) {
  num sum = 0;
  for (final order in orders) {
    if (order['escrow'] == escrow) sum += order['total'];
  }
  return sum;
}

// "طلب رقم ١٢"
String orderNumber(Map order) => 'طلب رقم ${arabicDigits('${order['id']}')}';

// The items in one short line: "آيفون ×٢، شاحن ×١".
String itemsLine(Map order) {
  final parts = <String>[];
  for (final item in order['order_items']) {
    parts.add('${item['name']} ×${arabicDigits('${item['quantity']}')}');
  }
  return parts.join('، ');
}

// The four reasons a customer can pick when reporting a problem: the
// database word and its Arabic label.
const disputeReasons = [
  ['not_received', 'لم أستلم الطلب'],
  ['different', 'المنتج مختلف'],
  ['damaged', 'المنتج تالف'],
  ['other', 'أخرى'],
];

// The Arabic label of a dispute reason.
String reasonText(String reason) {
  for (final pair in disputeReasons) {
    if (pair[0] == reason) return pair[1];
  }
  return reason;
}

// Where a dispute stands: open, or the admin's decision.
String decisionText(String status) {
  switch (status) {
    case 'refunded':
      return 'أُعيد المبلغ للعميل';
    case 'released':
      return 'حُوِّل المبلغ للبائع';
    default:
      return 'قيد المراجعة لدى الإدارة';
  }
}

// The order's dispute, or null. The database allows one per order, so
// Supabase may send it as one object or as a list of one.
Map? disputeOf(Map order) {
  final dispute = order['disputes'];
  if (dispute is List) return dispute.isEmpty ? null : dispute.first;
  return dispute;
}

// The Arabic text of one notification. The database stores only its
// kind ('placed', 'paid', ...), so all the wording lives here.
// [order] needs id, total, escrow and locations → stores.
String notificationText(String kind, Map order, bool isSeller) {
  final number = 'رقم ${arabicDigits('${order['id']}')}';
  final total = arabicPrice(order['total']);
  final store = order['locations']['stores']?['business_name'] ?? 'البائع';
  final refunded = order['escrow'] == 'refunded';
  switch (kind) {
    case 'placed':
      return isSeller
          ? 'طلب جديد $number ($total)، لديك ٥ دقائق للقبول'
          : 'تم إرسال طلبك $number إلى $store، بانتظار القبول';
    case 'accepted':
      return isSeller
          ? 'قبلت الطلب $number، بانتظار دفع العميل'
          : 'قبل $store طلبك $number، ادفع خلال ٥ دقائق';
    case 'rejected':
      return isSeller ? 'رفضت الطلب $number' : 'رفض $store طلبك $number';
    case 'paid':
      return isSeller
          ? 'دفع العميل $total للطلب $number، المبلغ محجوز حتى التسليم'
          : 'تم الدفع، المبلغ محجوز. رمز الاستلام في صفحة الطلب';
    case 'cancelled':
      if (isSeller) {
        return 'ألغى العميل الطلب $number${refunded ? ' وأُعيد المبلغ للعميل' : ''}';
      }
      return 'ألغيت طلبك $number${refunded ? ' وأُعيد المبلغ إليك' : ''}';
    case 'done':
      return isSeller
          ? 'تم تسليم الطلب $number، أُضيف $total إلى رصيدك'
          : 'تم استلام طلبك $number، حُوّل المبلغ للبائع';
    case 'disputed':
      return 'فُتح نزاع على الطلب $number';
    case 'dispute_refunded':
      return 'أعادت الإدارة مبلغ الطلب $number للعميل';
    case 'dispute_released':
      return 'حوّلت الإدارة مبلغ الطلب $number للبائع';
    default: // 'expired'
      return isSeller ? 'انتهت مهلة الطلب $number' : 'انتهت مهلة طلبك $number';
  }
}

// Turns a database error into one clear Arabic line. The functions in
// the database raise short English words (see the orders migration).
String errorText(Object error) {
  if (error is! PostgrestException) return 'تعذّر الاتصال، حاول مرة أخرى';
  const lines = {
    'own_store': 'لا يمكنك الطلب من متجرك',
    'store_cannot_buy': 'المتجر يبيع فقط ولا يمكنه الطلب',
    'empty_order': 'اختر منتجًا واحدًا على الأقل',
    'not_available': 'المنتج لم يعد متوفرًا في هذا الفرع',
    'out_of_stock': 'الكمية غير متوفرة الآن',
    'expired': 'انتهت المهلة',
    'wrong_status': 'لم يعد هذا الإجراء متاحًا',
    'wrong_code': 'الرمز غير صحيح',
    'already_rated': 'قيّمت هذا الطلب من قبل',
    'not_allowed': 'غير مسموح',
    // messages (see the messages migration)
    'not_seller': 'لا يمكن مراسلة هذا الحساب',
    'chat_exists': 'لديك محادثة مع هذا البائع',
    'not_accepted': 'بانتظار قبول البائع',
    'bad_image': 'تعذّر إرسال الصورة، حاول مرة أخرى',
    'chat_blocked': 'المحادثة محظورة',
    'chat_deleted': 'حُذفت المحادثة',
    'empty_message': 'اكتب رسالة أولًا',
    // admin (see the admin migration)
    'blocked': 'حسابك موقوف',
    'in_dispute': 'الطلب عليه نزاع لدى الإدارة',
    'dispute_exists': 'أبلغت عن هذا الطلب من قبل',
    'dispute_closed': 'أُغلق النزاع، المحادثة للقراءة فقط',
  };
  return lines[error.message] ?? 'تعذّر الاتصال، حاول مرة أخرى';
}

// An icon with a centered text, for an empty list.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.text,
    this.icon = Icons.receipt_long,
  });

  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 48, color: color),
          const SizedBox(height: 12),
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(color: color),
          ),
        ],
      ),
    );
  }
}
