import 'package:supabase_flutter/supabase_flutter.dart';

// Does a store's branch carry my phone (phone of a fixed branch,
// driver_phone of a mobile one)? Then my account only runs that branch:
// it accepts orders, answers messages and shares its position, and sees
// no selling tools (no "ابدأ البيع", no "إعلاناتي").
// An individual's own spot also has his phone, so my own locations don't count.
Future<bool> isBranchRunner() async {
  final db = Supabase.instance.client;
  final myId = db.auth.currentUser!.id;
  final me = await db.from('profiles').select('phone').eq('id', myId).single();
  final phone = me['phone'] as String;
  final rows = await db
      .from('locations')
      .select('id')
      .or('phone.eq.$phone,driver_phone.eq.$phone')
      .neq('owner', myId)
      .limit(1);
  return rows.isNotEmpty;
}
