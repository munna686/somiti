import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// An image from the server (URL), a data URI (base64), a picked file on the web (blob URL)
/// or a picked file on a phone (local path).
ImageProvider imageFrom(String src) {
  if (src.startsWith('data:')) {
    try {
      final comma = src.indexOf(',');
      final base64Str = comma >= 0 ? src.substring(comma + 1) : src;
      return MemoryImage(base64Decode(base64Str));
    } catch (_) {}
  }
  if (kIsWeb || src.startsWith('http') || src.startsWith('blob:')) {
    return NetworkImage(src);
  }
  return FileImage(File(src));
}

class MemberAvatar extends StatelessWidget {
  final String name;
  final String? photoUrl;
  final double radius;
  const MemberAvatar({super.key, required this.name, this.photoUrl, this.radius = 20});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final initial = name.trim().isEmpty ? '?' : name.trim().characters.first.toUpperCase();
    return CircleAvatar(
      radius: radius,
      backgroundColor: scheme.primaryContainer,
      foregroundImage: photoUrl == null ? null : imageFrom(photoUrl!),
      onForegroundImageError: photoUrl == null ? null : (_, __) {},
      child: Text(initial,
          style: TextStyle(fontSize: radius * 0.8, fontWeight: FontWeight.w700, color: scheme.onPrimaryContainer)),
    );
  }
}

/// Tap-to-zoom image, used for payment proofs.
class ZoomableImage extends StatelessWidget {
  final String src;
  final double height;
  const ZoomableImage({super.key, required this.src, this.height = 220});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => showDialog<void>(
        context: context,
        builder: (c) => Dialog.fullscreen(
          backgroundColor: Colors.black,
          child: Stack(children: [
            Positioned.fill(child: InteractiveViewer(child: Image(image: imageFrom(src), fit: BoxFit.contain))),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton(
                  onPressed: () => Navigator.pop(c), icon: const Icon(Icons.close, color: Colors.white)),
            ),
          ]),
        ),
      ),
      child: Image(
        image: imageFrom(src),
        height: height,
        width: double.infinity,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) =>
            SizedBox(height: height, child: const Center(child: Icon(Icons.broken_image_outlined, size: 40))),
      ),
    );
  }
}
