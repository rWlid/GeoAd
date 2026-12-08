import 'package:supabase_flutter/supabase_flutter.dart';

// An individual seller has two spots (two locations rows):
//   live spot:  moves with his phone (driver_phone is his phone).
//   place spot: stands at one of his saved places (no driver_phone).
// Each has its own on/off, and each holds at most one of his ads.

// Creates my two spots if they are missing and returns the live one's id.
Future<int> getMySpot() async {
  final db = Supabase.instance.client;
  final id = await db.rpc('my_spot');
  await db.rpc('my_place_spot');
  return id as int;
}

// True when [spot] is an individual's live spot (not his place spot).
bool isLiveSpot(Map spot) => spot['driver_phone'] != null;

// The name an individual sees for one of his spots.
String spotLabel(Map spot) =>
    isLiveSpot(spot) ? 'موقعي المباشر' : 'مكاني الثابت';

// True when I'm a store. A store only sells; it can't order.
Future<bool> isStore() async {
  final db = Supabase.instance.client;
  final profile = await db
      .from('profiles')
      .select('is_business')
      .eq('id', db.auth.currentUser!.id)
      .single();
  return profile['is_business'] == true;
}

// True when I can sell: a store, or an individual who started selling
// (he has a spot). Only reads; never creates the spot.
Future<bool> canSell() async {
  final db = Supabase.instance.client;
  final myId = db.auth.currentUser!.id;
  final profile = await db
      .from('profiles')
      .select('is_business')
      .eq('id', myId)
      .single();
  if (profile['is_business'] == true) return true;
  final spots = await db.from('locations').select('id').eq('owner', myId);
  return spots.isNotEmpty;
}
