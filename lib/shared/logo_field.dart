import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:geo_ad/shared/ad_row.dart';

// The store logo, shared by the onboarding form and "تعديل الحساب": the
// field that picks it, the round preview, and the code that saves it with
// the rest of the profile.

const String _logoLabel = 'الشعار (اختياري)';
const String _noLogo = 'بدون شعار';
const String _pickLogo = 'اختيار شعار';
const String _changeLogo = 'تغيير الشعار';
const String _removeLogo = 'إزالة الشعار';
const String _logoPreparing = 'جار تجهيز الشعار…';
// The same field for a personal account says "الصورة" instead.
const String _photoLabel = 'الصورة (اختياري)';
const String _noPhoto = 'بدون صورة';
const String _pickPhoto = 'اختيار صورة';
const String _changePhoto = 'تغيير الصورة';
const String _removePhoto = 'إزالة الصورة';
const String _photoPreparing = 'جار تجهيز الصورة…';

const String _logoTooLargeError =
    'حجم الشعار أكبر من 5 ميجابايت، اختر صورة أصغر';
const String _logoUnsupportedError = 'الصيغة غير مدعومة، اختر صورة JPEG أو PNG';
const String _logoReadError =
    'حاول اختيار صورة أخرى، لم نتمكن من قراءة الصورة التي اخترتها';
const String _permissionError = 'ليست لديك صلاحية لتنفيذ هذا الإجراء';
const String _validationError = 'بعض البيانات غير صحيحة، راجعها وحاول مرة أخرى';
const String _unknownError = 'حدث خطأ غير متوقع، حاول مرة أخرى';

const int _maxLogoBytes = 5 * 1024 * 1024;

// Lets the person choose a logo from the gallery. Returns null when they
// cancel or the image can't be used; then onError gets the reason in
// Arabic (not JPEG/PNG, over 5 MB, or unreadable).
Future<PickedLogo?> pickLogo(void Function(String message) onError) async {
  try {
    final XFile? file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
    );
    if (file == null) return null;
    final Uint8List bytes = await file.readAsBytes();
    final PickedLogo? picked = PickedLogo.fromBytes(bytes);
    if (picked == null) {
      onError(_logoUnsupportedError);
      return null;
    }
    if (bytes.lengthInBytes > _maxLogoBytes) {
      onError(_logoTooLargeError);
      return null;
    }
    return picked;
  } catch (error) {
    debugPrint('Logo pick failed: $error');
    onError(_logoReadError);
    return null;
  }
}

// Saves my profile row with [values]. With [logo] it uploads the new logo
// first; with [remove] it clears the logo. In order: read the old logo
// path, upload the new one, update the row, then delete the old file. If
// anything fails the new file is deleted again, so the row never points
// at a missing logo. Throws; turn the error into a message with
// saveErrorMessage.
Future<void> saveLogo({
  required Map<String, dynamic> values,
  PickedLogo? logo,
  bool remove = false,
}) async {
  final SupabaseClient db = Supabase.instance.client;
  final User? user = db.auth.currentUser;
  if (user == null) throw const SaveFailure(_unknownError);

  final Map<String, dynamic> row = Map<String, dynamic>.of(values);
  String? oldPath;
  String? newPath;
  try {
    if (logo != null || remove) {
      // Read the old path first: if the update fails we must not delete a
      // logo that was already there.
      final Map<String, dynamic>? current = await db
          .from('profiles')
          .select('business_logo')
          .eq('id', user.id)
          .maybeSingle();
      oldPath = current?['business_logo'] as String?;
    }

    if (logo != null) {
      newPath = '${user.id}/logo.${logo.extension}';
      await db.storage.from('images').uploadBinary(
            newPath,
            logo.bytes,
            fileOptions: FileOptions(
              contentType: logo.contentType,
              upsert: true,
              cacheControl: '0',
            ),
          );
      row['business_logo'] = newPath;
    } else if (remove) {
      row['business_logo'] = null;
    }

    final List<Map<String, dynamic>> rows = await db
        .from('profiles')
        .update(row)
        .eq('id', user.id)
        .select('id');
    if (rows.isEmpty) throw const SaveFailure(_permissionError);
  } catch (_) {
    if (newPath != null && newPath != oldPath) await _deleteFile(newPath);
    rethrow;
  }

  if (oldPath != null && oldPath != newPath) await _deleteFile(oldPath);

  // The logo is saved at the same path each time, so its web address does
  // not change. Forget the cached picture so every screen shows the new one.
  for (final String? path in <String?>[oldPath, newPath]) {
    if (path != null) await NetworkImage(imageUrl(path)).evict();
  }
}

// Deletes a logo file. A failure only leaves an unused file behind, so it
// is logged and not shown.
Future<void> _deleteFile(String path) async {
  try {
    await Supabase.instance.client.storage.from('images').remove(<String>[
      path,
    ]);
  } catch (error) {
    debugPrint('Logo removal failed for $path: $error');
  }
}

// The Arabic message for an error thrown while saving the profile.
String saveErrorMessage(Object error) {
  if (error is SaveFailure) return error.message;
  if (error is PostgrestException) {
    if (error.code == '42501') return _permissionError;
    if (error.code == '22023' || error.code == '23514') {
      return _validationError;
    }
  }
  if (error is StorageException) {
    if (error.statusCode == '401' || error.statusCode == '403') {
      return _permissionError;
    }
    if (error.statusCode == '413') return _logoTooLargeError;
    if (error.statusCode == '400' || error.statusCode == '415') {
      return _validationError;
    }
  }
  return _unknownError;
}

// The logo part of a form: title, round preview, and the pick / change /
// remove buttons. Shows [logo] (just picked) or else [url] (already saved).
// With [person] it is a personal photo: "الصورة" and a person icon.
class LogoField extends StatelessWidget {
  const LogoField({
    super.key,
    required this.logo,
    this.url,
    this.person = false,
    required this.preparing,
    required this.enabled,
    required this.onPick,
    required this.onRemove,
  });

  final PickedLogo? logo;
  final String? url;
  final bool person;
  final bool preparing;
  final bool enabled;
  final VoidCallback onPick;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;
    final bool hasLogo = logo != null || url != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          person ? _photoLabel : _logoLabel,
          style: textTheme.titleSmall,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 16),
        Center(
          child: LogoPreview(
            bytes: logo?.bytes,
            url: url,
            busy: preparing,
            person: person,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          preparing
              ? (person ? _photoPreparing : _logoPreparing)
              : hasLogo
                  ? ''
                  : (person ? _noPhoto : _noLogo),
          style: textTheme.bodySmall,
          textAlign: TextAlign.center,
        ),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          children: <Widget>[
            TextButton.icon(
              onPressed: enabled ? onPick : null,
              icon: const Icon(Icons.photo_library_outlined),
              label: Text(
                hasLogo
                    ? (person ? _changePhoto : _changeLogo)
                    : (person ? _pickPhoto : _pickLogo),
              ),
            ),
            if (hasLogo)
              TextButton.icon(
                onPressed: enabled ? onRemove : null,
                icon: const Icon(Icons.delete_outline),
                label: Text(person ? _removePhoto : _removeLogo),
              ),
          ],
        ),
      ],
    );
  }
}

// A round logo: the picked [bytes], else the saved [url], else a store
// icon (a person icon with [person]). Shows a spinner while [busy].
class LogoPreview extends StatelessWidget {
  const LogoPreview({
    super.key,
    this.bytes,
    this.url,
    this.busy = false,
    this.person = false,
  });

  final Uint8List? bytes;
  final String? url;
  final bool busy;
  final bool person;

  static const double _radius = 40;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final Widget placeholder = Center(
      child: Icon(
        person ? Icons.person : Icons.storefront,
        size: _radius * 1.2,
      ),
    );
    Widget onError(BuildContext context, Object error, StackTrace? stack) =>
        placeholder;

    final Widget child;
    if (busy) {
      child = const Center(child: CircularProgressIndicator());
    } else if (bytes != null) {
      child = Image.memory(bytes!, fit: BoxFit.cover, errorBuilder: onError);
    } else if (url != null) {
      child = Image.network(url!, fit: BoxFit.cover, errorBuilder: onError);
    } else {
      child = placeholder;
    }

    return CircleAvatar(
      radius: _radius,
      backgroundColor: colors.primaryContainer,
      foregroundColor: colors.onPrimaryContainer,
      child: ClipOval(
        child: SizedBox.square(dimension: _radius * 2, child: child),
      ),
    );
  }
}

// A logo the person just picked: its bytes and whether it is JPEG or PNG
// (read from the first bytes of the file, not from its name).
class PickedLogo {
  const PickedLogo({
    required this.bytes,
    required this.extension,
    required this.contentType,
  });

  final Uint8List bytes;
  final String extension;
  final String contentType;

  // Null when the bytes are neither JPEG nor PNG.
  static PickedLogo? fromBytes(Uint8List bytes) {
    if (_hasPrefix(bytes, const <int>[0xFF, 0xD8, 0xFF])) {
      return PickedLogo(
        bytes: bytes,
        extension: 'jpg',
        contentType: 'image/jpeg',
      );
    }
    if (_hasPrefix(bytes, const <int>[0x89, 0x50, 0x4E, 0x47])) {
      return PickedLogo(
        bytes: bytes,
        extension: 'png',
        contentType: 'image/png',
      );
    }
    return null;
  }

  static bool _hasPrefix(Uint8List bytes, List<int> prefix) {
    if (bytes.length < prefix.length) return false;
    for (int i = 0; i < prefix.length; i++) {
      if (bytes[i] != prefix[i]) return false;
    }
    return true;
  }
}

// A save error that already carries its Arabic message.
class SaveFailure implements Exception {
  const SaveFailure(this.message);

  final String message;
}
