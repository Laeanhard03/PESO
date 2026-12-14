typedef RequiredNsrpEditor = Future<void> Function({
  Map<String, dynamic>? aiAutofill,
});

/// Opens the required NSRP form with suggestions from the saved resume when
/// that document already exists. The hosted profile worker flow owns its consent and errors.
Future<void> openRequiredNsrpForm({
  required bool resumeAlreadySaved,
  required Future<Map<String, dynamic>?> Function() readSavedResume,
  required RequiredNsrpEditor editForm,
}) async {
  final suggestions = resumeAlreadySaved ? await readSavedResume() : null;
  await editForm(aiAutofill: suggestions);
}
