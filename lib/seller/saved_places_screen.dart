import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:geo_ad/seller/pick_location_screen.dart';
import 'package:geo_ad/shared/swipe_background.dart';

// Adds a saved place, or edits [place] when given: pick it on the map,
// then name it. Returns the saved row, or null when he went back.
Future<Map<String, dynamic>?> editSavedPlace(
  BuildContext context, {
  Map<String, dynamic>? place,
}) async {
  final LatLng? picked = await Navigator.of(context).push<LatLng>(
    MaterialPageRoute(
      builder: (_) => PickLocationScreen(
        title: 'حدد المكان',
        start: place == null
            ? null
            : LatLng(
                (place['lat'] as num).toDouble(),
                (place['lng'] as num).toDouble(),
              ),
      ),
    ),
  );
  if (picked == null || !context.mounted) return null;

  final String? name = await showDialog<String>(
    context: context,
    builder: (_) => _PlaceNameDialog(start: place?['name'] ?? ''),
  );
  if (name == null) return null;

  final values = {
    'name': name,
    'lat': picked.latitude,
    'lng': picked.longitude,
  };
  final table = Supabase.instance.client.from('saved_places');
  final select = 'id, name, lat, lng';
  if (place == null) {
    return await table.insert(values).select(select).single();
  }
  return await table
      .update(values)
      .eq('id', place['id'])
      .select(select)
      .single();
}

// "اسم المكان": asks for a name of 2 to 30 letters, with the error under the field.
class _PlaceNameDialog extends StatefulWidget {
  const _PlaceNameDialog({required this.start});

  final String start;

  @override
  State<_PlaceNameDialog> createState() => _PlaceNameDialogState();
}

class _PlaceNameDialogState extends State<_PlaceNameDialog> {
  late final _name = TextEditingController(text: widget.start);
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  // Closes with the name if it is 2 to 30 letters long.
  void _save() {
    final name = _name.text.trim();
    final length = name.runes.length;
    if (length < 2 || length > 30) {
      setState(() => _error = 'اكتب اسماً من حرفين إلى ٣٠ حرفاً');
      return;
    }
    Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('اسم المكان'),
      content: TextField(
        controller: _name,
        autofocus: true,
        maxLength: 30,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _save(),
        decoration: InputDecoration(
          hintText: 'مثال: سوق الجمعة',
          errorText: _error,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('إلغاء'),
        ),
        FilledButton(onPressed: _save, child: const Text('حفظ')),
      ],
    );
  }
}

// "أماكني المحفوظة": the individual's private places. Tap or swipe from the
// left to edit, swipe from the right to delete. The place he stands at now
// has a "أنت هنا الآن" chip, and editing it moves his pin too.
class SavedPlacesScreen extends StatefulWidget {
  const SavedPlacesScreen({super.key});

  @override
  State<SavedPlacesScreen> createState() => _SavedPlacesScreenState();
}

class _SavedPlacesScreenState extends State<SavedPlacesScreen> {
  final _db = Supabase.instance.client;
  List<Map<String, dynamic>>? _places; // null = first load
  Map<String, dynamic>? _spot; // my place spot: id, place_id, is_sharing
  bool _loadFailed = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  // Loads my places and which one I stand at.
  Future<void> load() async {
    try {
      final places = await _db
          .from('saved_places')
          .select('id, name, lat, lng')
          .order('created_at');
      // my place spot (the one with no phone); none = never used
      final spot = await _db
          .from('locations')
          .select('id, place_id, is_sharing')
          .eq('owner', _db.auth.currentUser!.id)
          .isFilter('driver_phone', null)
          .maybeSingle();
      if (!mounted) return;
      setState(() {
        _places = places;
        _spot = spot;
        _loadFailed = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadFailed = true);
    }
  }

  // True when my place spot is on and at this place now.
  bool isHere(Map place) =>
      _spot?['is_sharing'] == true && _spot?['place_id'] == place['id'];

  // Shows a short message at the bottom.
  void say(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  // Adds a place, or edits [place]. If I stand at it, my pin moves too.
  Future<void> edit([Map<String, dynamic>? place]) async {
    try {
      final saved = await editSavedPlace(context, place: place);
      if (saved == null) return;
      if (place != null && isHere(place)) {
        await _db.rpc('stand_at_place', params: {'p_place': saved['id']});
      }
      await load();
    } catch (_) {
      if (mounted) say('تعذّر الحفظ، حاول مرة أخرى');
    }
  }

  // Asks before deleting a place.
  Future<bool> confirmDelete(Map place) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('حذف المكان؟'),
        content: Text('سيُحذف "${place['name']}" من أماكنك المحفوظة.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    return yes == true;
  }

  // Removes the row at once, then deletes the place. If my place spot
  // stood there, it is turned off too.
  Future<void> delete(Map<String, dynamic> place) async {
    final wasHere = isHere(place);
    setState(() => _places!.remove(place));
    try {
      await _db.from('saved_places').delete().eq('id', place['id']);
      if (wasHere) {
        await _db.rpc('leave_place');
        _spot!['is_sharing'] = false;
        if (mounted) say('توقف ظهورك لأن المكان حُذف');
      }
    } catch (_) {
      if (!mounted) return;
      say('تعذّر الحذف، حاول مرة أخرى');
      load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('أماكني المحفوظة'), centerTitle: true),
      floatingActionButton: _places == null || _places!.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: () => edit(),
              icon: const Icon(Icons.add_location_alt_outlined),
              label: const Text('أضف مكاناً'),
            ),
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        child: _body(),
      ),
    );
  }

  // The list, or a message when it is loading, failed, or empty.
  Widget _body() {
    final colors = Theme.of(context).colorScheme;
    if (_loadFailed) {
      return _Message(
        key: const ValueKey('failed'),
        icon: Icons.cloud_off,
        text: 'تعذّر تحميل أماكنك',
        buttonLabel: 'إعادة المحاولة',
        onPressed: load,
      );
    }
    final places = _places;
    if (places == null) {
      return const Center(
        key: ValueKey('loading'),
        child: CircularProgressIndicator(),
      );
    }
    if (places.isEmpty) {
      return _Message(
        key: const ValueKey('empty'),
        icon: Icons.bookmark_outline,
        text: 'لا توجد أماكن محفوظة',
        buttonLabel: 'أضف مكاناً',
        onPressed: () => edit(),
      );
    }
    return ListView(
      key: const ValueKey('list'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96), // room for the button
      children: [
        for (final place in places)
          Dismissible(
            key: ValueKey(place['id']),
            confirmDismiss: (direction) async {
              if (direction == DismissDirection.startToEnd) {
                return confirmDelete(place);
              }
              edit(place);
              return false;
            },
            onDismissed: (_) => delete(place),
            background: const SwipeBackground(isDelete: true),
            secondaryBackground: const SwipeBackground(isDelete: false),
            child: Card(
              child: ListTile(
                minVerticalPadding: 16,
                leading: Icon(Icons.place_outlined, color: colors.primary),
                title: Text(place['name']),
                trailing: isHere(place)
                    ? Chip(
                        label: const Text('أنت هنا الآن'),
                        backgroundColor: Colors.green.shade50,
                        side: BorderSide(color: Colors.green.shade300),
                        labelStyle: TextStyle(color: Colors.green.shade800),
                        visualDensity: VisualDensity.compact,
                      )
                    : null,
                onTap: () => edit(place),
              ),
            ),
          ),
      ],
    );
  }
}

// A centered icon, a message, and a button (empty or failed list).
class _Message extends StatelessWidget {
  const _Message({
    super.key,
    required this.icon,
    required this.text,
    required this.buttonLabel,
    required this.onPressed,
  });

  final IconData icon;
  final String text;
  final String buttonLabel;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: colors.onSurfaceVariant),
            const SizedBox(height: 16),
            Text(text, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 16),
            FilledButton(onPressed: onPressed, child: Text(buttonLabel)),
          ],
        ),
      ),
    );
  }
}
