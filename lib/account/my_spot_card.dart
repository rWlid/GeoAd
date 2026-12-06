import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:geo_ad/map/my_position.dart';
import 'package:geo_ad/seller/my_spot.dart';
import 'package:geo_ad/seller/saved_places_screen.dart';
import 'package:geo_ad/shared/branch_status.dart';

// "مكاني الآن" in حسابي for an individual seller: his two spots, each with
// its own switch.
//   موقعي المباشر: his phone sends its position every 30 s while this card
//                  is on screen (like DriverCard).
//   مكاني الثابت:  stands at one of his saved places until he turns it off.
class MySpotCard extends StatefulWidget {
  const MySpotCard({super.key});

  @override
  State<MySpotCard> createState() => _MySpotCardState();
}

class _MySpotCardState extends State<MySpotCard> {
  final _db = Supabase.instance.client;
  Map<String, dynamic>? _live; // null = still loading
  Map<String, dynamic>? _place;
  bool _loadFailed = false;
  bool _sendFailed = false; // the last live update did not go through
  bool _saving = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    loadSpots();
    // Does nothing unless the live spot is on.
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => sendPosition());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  bool get liveOn => _live!['is_sharing'] == true;
  bool get placeOn => _place!['is_sharing'] == true;

  // Loads my two spots, creating the place spot for sellers who started
  // before it existed.
  Future<void> loadSpots() async {
    try {
      await getMySpot();
      final rows = await _db
          .from('locations')
          .select('id, is_sharing, shared_at, place_id, address, driver_phone')
          .eq('owner', _db.auth.currentUser!.id);
      if (!mounted) return;
      setState(() {
        _live = rows.firstWhere(isLiveSpot);
        _place = rows.firstWhere((row) => !isLiveSpot(row));
        _loadFailed = false;
      });
      sendPosition(); // live left on last time continues right away
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadFailed = true);
    }
  }

  // Saves my live position (or none) and whether it shows, like DriverCard.
  Future<void> shareLocation(Position? position, bool sharing) async {
    await _db.rpc(
      'share_location',
      params: {
        'branch_id': _live!['id'],
        'new_lat': position?.latitude,
        'new_lng': position?.longitude,
        'sharing': sharing,
      },
    );
    _live!['shared_at'] = DateTime.now().toIso8601String();
  }

  // While live is on, sends my current position.
  Future<void> sendPosition() async {
    if (_live == null || !liveOn || _saving) return;
    final position = await getMyPosition();
    var ok = position != null;
    if (ok) {
      try {
        await shareLocation(position, true);
      } catch (_) {
        ok = false;
      }
    }
    if (!mounted) return;
    setState(() => _sendFailed = !ok);
  }

  // Runs one change on [spot]: the switch moves at once, and moves back
  // (with a message) if [save] fails.
  Future<void> change(
    Map<String, dynamic> spot,
    Map<String, dynamic> newValues,
    Future<void> Function() save,
  ) async {
    HapticFeedback.selectionClick();
    final old = Map<String, dynamic>.of(spot);
    setState(() {
      spot.addAll(newValues);
      _saving = true;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      await save();
      if (!mounted) return;
      setState(() => _sendFailed = false);
    } catch (_) {
      if (!mounted) return;
      setState(() => spot.addAll(old));
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('تعذّر الحفظ، حاول مرة أخرى')),
        );
    }
    if (mounted) setState(() => _saving = false);
  }

  // The live switch. On needs location permission.
  Future<void> setLive(bool on) async {
    if (!on) {
      await change(_live!, {
        'is_sharing': false,
      }, () => shareLocation(null, false));
      return;
    }
    setState(() => _saving = true);
    final position = await getMyPosition();
    if (!mounted) return;
    setState(() => _saving = false);
    if (position == null) {
      showLocationNeeded(ScaffoldMessenger.of(context));
      return;
    }
    await change(_live!, {
      'is_sharing': true,
    }, () => shareLocation(position, true));
  }

  // The place switch. On with no place yet asks for one first.
  Future<void> setPlace(bool on) async {
    if (!on) {
      await change(_place!, {
        'is_sharing': false,
      }, () => _db.rpc('leave_place'));
      return;
    }
    if (_place!['place_id'] == null) {
      await choosePlace();
      return;
    }
    await change(
      _place!,
      {'is_sharing': true},
      () => _db.rpc('stand_at_place', params: {'p_place': _place!['place_id']}),
    );
  }

  // Puts my place spot at one of my saved places and turns it on.
  Future<void> standAt(Map<String, dynamic> place) {
    return change(_place!, {
      'is_sharing': true,
      'place_id': place['id'],
      'address': place['name'],
    }, () => _db.rpc('stand_at_place', params: {'p_place': place['id']}));
  }

  // He picks a saved place (or adds a new one) in a sheet.
  // Nothing changes if he closes the sheet.
  Future<void> choosePlace() async {
    final picked = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => const _PlacesSheet(),
    );
    if (picked == null || !mounted) return;
    if (picked['add'] == true) {
      try {
        final place = await editSavedPlace(context);
        if (place != null && mounted) await standAt(place);
      } catch (_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذّر الحفظ، حاول مرة أخرى')),
        );
      }
      return;
    }
    await standAt(picked);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_loadFailed) {
      return Card(
        child: ListTile(
          leading: const Icon(Icons.cloud_off),
          title: const Text('تعذّر تحميل مكانك'),
          trailing: TextButton(
            onPressed: loadSpots,
            child: const Text('إعادة المحاولة'),
          ),
        ),
      );
    }
    if (_live == null) return const SizedBox(height: 8);

    final grey = TextStyle(color: theme.colorScheme.onSurfaceVariant);
    final String liveText;
    if (!liveOn) {
      liveText = 'متوقف';
    } else if (_sendFailed) {
      liveText = 'تعذّر تحديث موقعك، سنحاول مرة أخرى';
    } else {
      liveText = 'يظهر وأنت تتحرك · آخر تحديث ${_ago(_live!['shared_at'])}';
    }
    final placeName = _place!['address'];
    final String placeText;
    if (_place!['place_id'] == null) {
      placeText = 'اختر مكاناً من أماكنك المحفوظة';
    } else if (placeOn) {
      placeText = 'يظهر في: $placeName حتى توقفه';
    } else {
      placeText = 'متوقف · $placeName';
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text('مكاني الآن', style: theme.textTheme.titleMedium),
            ),
            SwitchListTile(
              secondary: const Icon(Icons.directions_walk),
              title: const Text('موقعي المباشر'),
              subtitle: Text(liveText, style: grey),
              value: liveOn,
              onChanged: _saving ? null : setLive,
            ),
            if (liveOn)
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(72, 0, 16, 8),
                child: Text(
                  'أبقِ التطبيق مفتوحاً ليتحرك موقعك',
                  style: theme.textTheme.bodySmall?.merge(grey),
                ),
              ),
            const Divider(height: 1, indent: 16, endIndent: 16),
            SwitchListTile(
              secondary: const Icon(Icons.place),
              title: const Text('مكاني الثابت'),
              subtitle: Text(placeText, style: grey),
              value: placeOn,
              onChanged: _saving ? null : setPlace,
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Padding(
                padding: const EdgeInsetsDirectional.only(start: 60),
                child: TextButton(
                  onPressed: _saving ? null : choosePlace,
                  child: Text(
                    _place!['place_id'] == null ? 'اختر المكان' : 'غيّر المكان',
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// "الآن", "قبل دقيقة", "قبل ٥ دقائق" since [sharedAt].
String _ago(String? sharedAt) {
  if (sharedAt == null) return 'الآن';
  final minutes = DateTime.now().difference(DateTime.parse(sharedAt)).inMinutes;
  if (minutes < 1) return 'الآن';
  return 'قبل ${countText(minutes, const ['دقيقة', 'دقيقتين', 'دقائق', 'دقيقة'])}';
}

// The saved places sheet. Returns the tapped place, {'add': true} for
// "+ أضف مكاناً جديداً", or null when closed.
class _PlacesSheet extends StatefulWidget {
  const _PlacesSheet();

  @override
  State<_PlacesSheet> createState() => _PlacesSheetState();
}

class _PlacesSheetState extends State<_PlacesSheet> {
  final _db = Supabase.instance.client;
  List<Map<String, dynamic>>? _places; // null = loading
  Position? _me; // last known position, for distances (may stay null)

  @override
  void initState() {
    super.initState();
    load();
  }

  // Loads my saved places and my last known position.
  Future<void> load() async {
    final List<Map<String, dynamic>> places;
    try {
      places = await _db
          .from('saved_places')
          .select('id, name, lat, lng')
          .order('created_at');
    } catch (_) {
      if (mounted) Navigator.of(context).pop(); // the card stays as it was
      return;
    }
    Position? me;
    try {
      me = await Geolocator.getLastKnownPosition();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _places = places;
      _me = me;
    });
  }

  // "قريب منك", "٣٠٠ م" or "١٫٢ كم" from me to [place], or null if my position is unknown.
  String? distanceTo(Map place) {
    if (_me == null) return null;
    final meters = Geolocator.distanceBetween(
      _me!.latitude,
      _me!.longitude,
      (place['lat'] as num).toDouble(),
      (place['lng'] as num).toDouble(),
    );
    if (meters < 50) return 'قريب منك';
    if (meters < 1000) return '${arabicDigits('${meters.round()}')} م';
    return '${arabicDigits((meters / 1000).toStringAsFixed(1)).replaceAll('.', '٫')} كم';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final places = _places;
    return SafeArea(
      child: AnimatedSize(
        duration: const Duration(milliseconds: 200),
        child: places == null
            ? const SizedBox(
                height: 120,
                child: Center(child: CircularProgressIndicator()),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                    child: Text(
                      'أماكني المحفوظة',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  if (places.isEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                      child: Text(
                        'احفظ الأماكن التي تبيع فيها عادة',
                        style: TextStyle(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final place in places)
                          ListTile(
                            leading: const Icon(Icons.place_outlined),
                            title: Text(place['name']),
                            trailing: distanceTo(place) == null
                                ? null
                                : Text(distanceTo(place)!),
                            onTap: () => Navigator.of(context).pop(place),
                          ),
                        ListTile(
                          leading: Icon(
                            Icons.add,
                            color: theme.colorScheme.primary,
                          ),
                          title: Text(
                            'أضف مكاناً جديداً',
                            style: TextStyle(color: theme.colorScheme.primary),
                          ),
                          onTap: () => Navigator.of(context).pop({'add': true}),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              ),
      ),
    );
  }
}
