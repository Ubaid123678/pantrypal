import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'models.dart';
import 'theme.dart';

Uint8List thumbnail(Uint8List bytes) {
  if (bytes.length > 8 * 1024 * 1024) throw const FormatException();
  final decoder = img.findDecoderForData(bytes);
  final info = decoder?.startDecode(bytes);
  if (info == null ||
      info.width * info.height > 16000000 ||
      info.width < 1 ||
      info.height < 1) {
    throw const FormatException();
  }
  final frame = decoder!.decodeFrame(0);
  if (frame == null) throw const FormatException();
  final crop = img.copyResizeCropSquare(
    img.bakeOrientation(frame),
    size: 256,
    interpolation: img.Interpolation.average,
  );
  final clean = img.Image(width: 256, height: 256, numChannels: 3);
  img.compositeImage(clean, crop);
  for (final quality in [86, 70, 50]) {
    final result = img.encodeJpg(clean, quality: quality);
    if (result.length <= 65536) return result;
  }
  throw const FormatException();
}

class ProfilePhoto extends ChangeNotifier {
  ProfilePhoto(String uid)
    : ref = FirebaseFirestore.instance.collection('avatars').doc(uid) {
    _sub = ref.snapshots().listen(
      (doc) {
        final raw = doc.data()?['image'];
        bytes = raw is Blob ? raw.bytes : null;
        error = false;
        notifyListeners();
      },
      onError: (_) {
        error = true;
        notifyListeners();
      },
    );
  }
  final DocumentReference<Json> ref;
  late final StreamSubscription<DocumentSnapshot<Json>> _sub;
  bool error = false;
  Uint8List? bytes;

  Future<void> save(Uint8List? next) async {
    if (next == null) {
      await ref.delete();
      return;
    }
    await ref.firestore.runTransaction((tx) async {
      final old = await tx.get(ref);
      tx.set(ref, {
        'image': Blob(next),
        'version': (old.data()?['version'] as int? ?? 0) + 1,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  @override
  void dispose() {
    _sub.cancel();
    bytes = null;
    super.dispose();
  }
}

class Avatar extends StatelessWidget {
  const Avatar({
    super.key,
    required this.photo,
    required this.name,
    this.size = 34,
  });
  final ProfilePhoto photo;
  final String? name;
  final double size;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: photo,
    builder: (context, _) {
      final parts = (name ?? '')
          .trim()
          .split(RegExp(r'\s+'))
          .where((s) => s.isNotEmpty)
          .toList();
      final initials = parts.isEmpty
          ? ''
          : (parts.first.characters.first +
                    (parts.length > 1 ? parts.last.characters.first : ''))
                .toUpperCase();
      final fallback = CircleAvatar(
        radius: size / 2,
        backgroundColor: leafColor,
        child: initials.isEmpty
            ? const Icon(Icons.person_outline)
            : Text(
                initials,
                style: TextStyle(
                  fontSize: size * .37,
                  color: gardenColor,
                  fontWeight: FontWeight.bold,
                ),
              ),
      );
      if (photo.bytes == null) return fallback;
      return ClipOval(
        child: Image.memory(
          photo.bytes!,
          width: size,
          height: size,
          cacheWidth: 256,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => fallback,
        ),
      );
    },
  );
}

class PhotoEditor extends StatefulWidget {
  const PhotoEditor({super.key, required this.photo, required this.name});
  final ProfilePhoto photo;
  final String? name;
  @override
  State<PhotoEditor> createState() => _PhotoEditorState();
}

class _PhotoEditorState extends State<PhotoEditor> {
  bool busy = false;
  Future<void> edit(bool remove) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      Uint8List? preview;
      if (!remove) {
        final file = await ImagePicker().pickImage(
          source: ImageSource.gallery,
          maxWidth: 1280,
          maxHeight: 1280,
          requestFullMetadata: false,
        );
        if (file == null) return;
        if (await file.length() > 8 * 1024 * 1024) {
          throw const FormatException();
        }
        preview = await compute(thumbnail, await file.readAsBytes());
      }
      if (!mounted) return;
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(remove ? 'Remove profile photo?' : 'Save profile photo?'),
          content: preview == null
              ? const Text(
                  'Your initials will appear on all signed-in devices.',
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ClipOval(
                      child: Image.memory(preview, width: 144, height: 144),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Only this thumbnail will sync to your account.',
                    ),
                  ],
                ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(remove ? 'Remove' : 'Save'),
            ),
          ],
        ),
      );
      if (ok == true && mounted) await widget.photo.save(preview);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e is FormatException ? 'Choose a smaller JPEG or PNG image.' : 'Could not update photo. Check your connection and permissions.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.photo,
    builder: (context, _) => Column(
      children: [
        Avatar(photo: widget.photo, name: widget.name, size: 96),
        if (widget.photo.error) const Text('Profile photo unavailable.'),
        if (busy) const LinearProgressIndicator(),
        Wrap(
          children: [
            TextButton.icon(
              onPressed: busy ? null : () => edit(false),
              icon: const Icon(Icons.photo_library_outlined),
              label: Text(
                widget.photo.bytes == null ? 'Choose photo' : 'Replace photo',
              ),
            ),
            if (widget.photo.bytes != null)
              TextButton(
                onPressed: busy ? null : () => edit(true),
                child: const Text('Remove'),
              ),
          ],
        ),
      ],
    ),
  );
}
