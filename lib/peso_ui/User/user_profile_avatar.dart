import 'dart:typed_data';

import 'package:flutter/material.dart';

/// A private profile picture or a local, license-free avatar preset.
/// Photos are fetched only through PESO's authenticated owner-only API.
const pesoAvatarStyles = <String>['leaf', 'briefcase', 'sun', 'person'];

IconData pesoAvatarIcon(String value) {
  switch (value) {
    case 'leaf':
      return Icons.spa_rounded;
    case 'briefcase':
      return Icons.work_rounded;
    case 'sun':
      return Icons.wb_sunny_rounded;
    default:
      return Icons.person_rounded;
  }
}

class PesoProfileAvatar extends StatelessWidget {
  const PesoProfileAvatar({
    super.key,
    this.style = 'person',
    this.photoBytes,
    this.photoUrl,
    this.radius = 26,
  });
  final String style;
  final Uint8List? photoBytes;
  final String? photoUrl;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final photoBytesAvailable =
        style == 'photo' && photoBytes != null && photoBytes!.isNotEmpty;
    final photoUri = Uri.tryParse(photoUrl ?? '');
    final safePhotoUrl =
        style == 'photo' &&
        photoUri != null &&
        photoUri.scheme == 'https' &&
        (photoUri.host == 'googleusercontent.com' ||
            photoUri.host.endsWith('.googleusercontent.com'));
    return CircleAvatar(
      radius: radius,
      backgroundColor: const Color(0xFFDBF0E1),
      foregroundColor: const Color(0xFF006D37),
      backgroundImage: photoBytesAvailable ? MemoryImage(photoBytes!) : null,
      child: photoBytesAvailable
          ? null
          : safePhotoUrl
          ? ClipOval(
              child: Image.network(
                photoUrl!,
                width: radius * 2,
                height: radius * 2,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) =>
                    Icon(pesoAvatarIcon(style), size: radius * 1.1),
              ),
            )
          : Icon(pesoAvatarIcon(style), size: radius * 1.1),
    );
  }
}
