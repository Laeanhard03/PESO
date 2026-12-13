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
    this.localProcessingAllowed = true,
  });

  final String fileName;
  final String category;
  final String mimeType;
  final Uint8List bytes;

  /// Owner-scoped GridFS ID returned by the authenticated upload API.
  /// Hosted ChatGPT jobs reference this ID rather than re-uploading bytes.
  final String? storedArtifactId;

  /// False when the applicant declined resume/form processing consent.
  final bool localProcessingAllowed;

  ProfileArtifactInput withStoredArtifactId(String id) => ProfileArtifactInput(
    fileName: fileName,
    category: category,
    mimeType: mimeType,
    bytes: bytes,
    storedArtifactId: id,
    localProcessingAllowed: localProcessingAllowed,
  );

  /// Keep the source document while withholding it from profile extraction.
  ProfileArtifactInput withoutLocalProcessing() => ProfileArtifactInput(
    fileName: fileName,
    category: category,
    mimeType: mimeType,
    bytes: bytes,
    storedArtifactId: storedArtifactId,
    localProcessingAllowed: false,
  );

  /// Re-enable extraction after the applicant gives processing consent.
  ProfileArtifactInput withLocalProcessingConsent() => ProfileArtifactInput(
    fileName: fileName,
    category: category,
    mimeType: mimeType,
    bytes: bytes,
    storedArtifactId: storedArtifactId,
    localProcessingAllowed: true,
  );

  /// Only an original uploaded resume is included in profile extraction.
  /// Resume-builder templates contain example content, so send only their
  /// changed field text. NSRP PDFs may contain government identifiers.
  bool get includeInProfileExtraction =>
      localProcessingAllowed && category == 'resume_upload';

  /// A saved artifact can be read by owner-scoped ID without copying its bytes
  /// into the request. Inline files still need bytes. Only supported uploaded
  /// resume formats are eligible for profile extraction.
  bool get canBeProfileExtracted {
    const supportedMimeTypes = <String>{
      'application/pdf',
      'image/jpeg',
      'image/png',
      'image/webp',
      'image/bmp',
      'image/gif',
    };
    final hasStoredId = storedArtifactId?.trim().isNotEmpty == true;
    return includeInAi &&
        (bytes.isNotEmpty || hasStoredId) &&
        supportedMimeTypes.contains(mimeType.toLowerCase());
  }

  /// Only consented resume uploads and applicant NSRP forms are read through MCP.
  /// Resume-builder templates contain example content, so send only their
  /// changed field text. NSRP PDFs may contain government identifiers.
  bool get includeInAi => localProcessingAllowed &&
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
