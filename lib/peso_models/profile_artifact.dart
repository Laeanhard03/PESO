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
      'image/jpeg',
      'image/png',
      'image/webp',
      'image/bmp',
      'image/gif',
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
