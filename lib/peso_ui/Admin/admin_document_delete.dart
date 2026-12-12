import 'package:flutter/material.dart';

import '../../peso_services/app_toast.dart';
import '../../peso_services/peso_api_client.dart';
import '../Reusable_Designs/peso_components.dart';

typedef ApplicantDocumentDeleter =
    Future<Map<String, dynamic>> Function(String uid, String kind);

/// Admin deletes an applicant's resume and/or NSRP Form 1: the PDF files and
/// the saved details. Asks which one first and confirms. Returns true when
/// something was deleted (so the caller can reload its list).
/// Used by both the Dashboard table and the Users page.
Future<bool> confirmAndDeleteApplicantDocuments(
  BuildContext context, {
  required String uid,
  required String name,
  ApplicantDocumentDeleter? deleter,
}) async {
  if (uid.trim().isEmpty) return false;
  final danger = PesoToneColors.of(context, PesoTone.danger).foreground;
  var kind = 'all';
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setDialog) {
        Widget option(String value, String label) => RadioListTile<String>(
          key: ValueKey('admin-delete-documents-$value'),
          contentPadding: EdgeInsets.zero,
          value: value,
          title: Text(label),
        );
        return AlertDialog(
          title: Text('Delete documents of $name?'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                RadioGroup<String>(
                  groupValue: kind,
                  onChanged: (v) => setDialog(() => kind = v ?? kind),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      option('all', 'Resume and NSRP Form 1'),
                      option('resume', 'Resume only'),
                      option('nsrp', 'NSRP Form 1 only'),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'This deletes the PDF and the saved details. It cannot be '
                  'undone. The applicant has to make them again before '
                  'applying or sending to PESO.',
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const Key('admin-delete-documents-confirm'),
              style: FilledButton.styleFrom(backgroundColor: danger),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    ),
  );
  if (confirmed != true || !context.mounted) return false;
  try {
    await (deleter ?? PesoApiClient.adminDeleteApplicantDocuments)(uid, kind);
    if (context.mounted) {
      AppToast.success(context, switch (kind) {
        'resume' => 'Deleted the resume of $name.',
        'nsrp' => 'Deleted the NSRP Form 1 of $name.',
        _ => 'Deleted the resume and NSRP Form 1 of $name.',
      });
    }
    return true;
  } catch (error) {
    if (context.mounted) {
      AppToast.error(
        context,
        error is PesoApiException ? error.message : 'Could not delete. Please retry.',
      );
    }
    return false;
  }
}
