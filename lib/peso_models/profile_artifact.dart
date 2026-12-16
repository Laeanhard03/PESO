import 'dart:convert';
import 'dart:typed_data';

/// A document produced or selected during profile onboarding.
/// `category` is one of: resume_upload, resume_builder, nsrp_form.
class ProfileArtifactInput {
  const ProfileArtifactInput({
    required this.fileName,
    required this.category,
    required this.mimeType,
    required this.bytes,
    this.storedArtifactId,
    this.profileProcessingAllowed = true,
  });

  final String fileName;
  final String category;
  final String mimeType;
  final Uint8List bytes;

  /// Owner-scoped GridFS ID returned by the authenticated upload API.
  /// Hosted ChatGPT jobs reference this ID rather than re-uploading bytes.
  final String? storedArtifactId;

  /// False when the applicant declined resume/form processing consent.
  final bool profileProcessingAllowed;

  ProfileArtifactInput withStoredArtifactId(String id) => ProfileArtifactInput(
    fileName: fileName,
    category: category,
    mimeType: mimeType,
    bytes: bytes,
    storedArtifactId: id,
    profileProcessingAllowed: profileProcessingAllowed,
  );

  /// Keep the source document while withholding it from profile processing.
  ProfileArtifactInput withoutProfileProcessingConsent() =>
      ProfileArtifactInput(
        fileName: fileName,
        category: category,
        mimeType: mimeType,
        bytes: bytes,
        storedArtifactId: storedArtifactId,
        profileProcessingAllowed: false,
      );

  /// Re-enable processing after the applicant gives consent.
  ProfileArtifactInput withProfileProcessingConsent() => ProfileArtifactInput(
    fileName: fileName,
    category: category,
    mimeType: mimeType,
    bytes: bytes,
    storedArtifactId: storedArtifactId,
    profileProcessingAllowed: true,
  );

  /// A saved artifact can be read by owner-scoped ID without copying its bytes
  /// into the request. Inline files still need bytes. Only supported resume
  /// and NSRP formats are eligible for the hosted profile worker.
  bool get canBeProcessedByProfileWorker {
    const supportedMimeTypes = <String>{
      'application/pdf',
      'application/msword',
      'application/rtf',
      'text/rtf',
      'text/plain',
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'image/jpeg',
      'image/png',
      'image/webp',
      'image/bmp',
      'image/gif',
      'image/heic',
      'image/heif',
    };
    final hasStoredId = storedArtifactId?.trim().isNotEmpty == true;
    return includeInProfileWorker &&
        (bytes.isNotEmpty || hasStoredId) &&
        supportedMimeTypes.contains(mimeType.toLowerCase());
  }

  /// Only consented resume uploads and applicant NSRP forms are read through MCP.
  /// Resume-builder templates contain example content, so send only their
  /// changed field text. NSRP PDFs may contain government identifiers.
  bool get includeInProfileWorker =>
      profileProcessingAllowed &&
      (category == 'resume_upload' || category == 'nsrp_form');

  static ProfileArtifactInput? fromBridgePayload(Object? rawPayload) {
    if (rawPayload is! Map) return null;
    final payload = Map<String, dynamic>.from(rawPayload);
    final encoded = payload['base64']?.toString() ?? '';
    if (encoded.isEmpty) return null;

    try {
      final bytes = base64Decode(encoded);
      if (bytes.isEmpty) return null;
      return ProfileArtifactInput(
        fileName: _safeFileName(
          payload['fileName']?.toString() ?? 'document.pdf',
        ),
        category: payload['category']?.toString() ?? 'resume_upload',
        mimeType: payload['mimeType']?.toString() ?? 'application/pdf',
        bytes: bytes,
      );
    } on FormatException {
      return null;
    }
  }

  static String _safeFileName(String value) {
    final base = value.split(RegExp(r'[/\\]')).last.trim();
    return base.isEmpty
        ? 'document.pdf'
        : base.replaceAll(RegExp(r'[^A-Za-z0-9._ -]'), '_');
  }
}

const profileFileTypes = <String, String>{
  'pdf': 'application/pdf',
  'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'doc': 'application/msword',
  'txt': 'text/plain',
  'rtf': 'application/rtf',
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'png': 'image/png',
  'webp': 'image/webp',
  'bmp': 'image/bmp',
  'gif': 'image/gif',
  'heic': 'image/heic',
  'heif': 'image/heif',
};

String? profileFileMime(String name, Uint8List? bytes) {
  if (bytes == null || bytes.isEmpty || bytes.length > 20 * 1024 * 1024) {
    return null;
  }
  final ext = name.split('.').last.toLowerCase();
  bool prefix(List<int> signature, [int offset = 0]) {
    if (bytes.length < offset + signature.length) return false;
    for (var i = 0; i < signature.length; i++) {
      if (bytes[offset + i] != signature[i]) return false;
    }
    return true;
  }

  final valid = switch (ext) {
    'pdf' => prefix('%PDF-'.codeUnits),
    'jpg' || 'jpeg' => prefix([255, 216, 255]),
    'png' => prefix([137, 80, 78, 71, 13, 10, 26, 10]),
    'webp' => prefix('RIFF'.codeUnits) && prefix('WEBP'.codeUnits, 8),
    'gif' => prefix('GIF87a'.codeUnits) || prefix('GIF89a'.codeUnits),
    'bmp' => prefix('BM'.codeUnits),
    'docx' => prefix([80, 75, 3, 4]),
    'doc' => prefix([208, 207, 17, 224, 161, 177, 26, 225]),
    'rtf' => RegExp(r'^\s*\{\\rtf\d', caseSensitive: false)
        .hasMatch(String.fromCharCodes(bytes.take(32))),
    'txt' => !bytes.any((v) => v < 32 && ![9, 10, 12, 13].contains(v)) &&
        !prefix('%PDF-'.codeUnits) && !prefix(r'{\rtf'.codeUnits),
    'heic' || 'heif' => bytes.length >= 16 && prefix('ftyp'.codeUnits, 4) &&
        RegExp('heic|heix|hevc|hevx|mif1|msf1')
            .hasMatch(String.fromCharCodes(bytes.skip(8).take(32))),
    _ => false,
  };
  return valid ? profileFileTypes[ext] : null;
}

/// A replacement wins over the saved list, which wins over the original
/// onboarding inputs. Only call after explicit processing consent.
List<ProfileArtifactInput> latestProfileDocuments({
  required List<Map<String, dynamic>> saved,
  required List<ProfileArtifactInput> fallback,
  ProfileArtifactInput? replacement,
}) {
  final byKind = <String, ProfileArtifactInput>{};
  final ids = <String>{};
  void add(ProfileArtifactInput input) {
    final item = input.withProfileProcessingConsent();
    if (!item.canBeProcessedByProfileWorker || byKind.containsKey(item.category)) return;
    final id = item.storedArtifactId?.trim() ?? '';
    if (id.isNotEmpty && !ids.add(id)) return;
    byKind[item.category] = item;
  }
  if (replacement != null) add(replacement);
  final sorted = [...saved]..sort((a, b) {
    int time(Map<String, dynamic> record) {
      final raw = record['uploadedAt'];
      if (raw is num) return raw.toInt();
      return DateTime.tryParse(raw.toString())?.millisecondsSinceEpoch ?? 0;
    }
    final order = time(b).compareTo(time(a));
    return order != 0 ? order : b['id'].toString().compareTo(a['id'].toString());
  });
  for (final file in sorted) {
    final kind = switch (file['category']) {
      'resume' || 'legacy_resume' || 'resume_pdf' || 'resume_upload' => 'resume_upload',
      'nsrp' || 'nsrp_pdf' || 'peso_form' || 'employment_form' ||
      'legacy_nsrp_form' || 'nsrp_form' => 'nsrp_form',
      _ => '',
    };
    final id = (file['id'] ?? file['storagePath'] ?? '').toString().trim();
    if (kind.isEmpty || id.isEmpty) continue;
    final name = (file['fileName'] ?? 'document.pdf').toString();
    final mime = (file['mimeType'] ?? '').toString().toLowerCase();
    add(ProfileArtifactInput(
      fileName: name,
      category: kind,
      mimeType: mime.isEmpty ? profileFileTypes[name.split('.').last.toLowerCase()] ?? '' : mime,
      bytes: Uint8List(0),
      storedArtifactId: id,
    ));
  }
  for (final item in fallback) { add(item); }
  return [
    if (byKind['resume_upload'] case final resume?) resume,
    if (byKind['nsrp_form'] case final nsrp?) nsrp,
  ];
}
