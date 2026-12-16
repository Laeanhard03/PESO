typedef SavedResumeReadResult = ({bool canProceed, Map<String, dynamic>? autofill});

typedef RequiredNsrpEditor = Future<void> Function({
  Map<String, dynamic>? aiAutofill,
});

/// Opens the required NSRP form with suggestions from the saved resume when
/// that document already exists. The hosted profile worker flow owns its consent and errors.
Future<void> openRequiredNsrpForm({
  required bool resumeAlreadySaved,
  required Future<SavedResumeReadResult> Function() readSavedResume,
  required RequiredNsrpEditor editForm,
}) async {
  final result = resumeAlreadySaved ? await readSavedResume() : (canProceed: true, autofill: null);
  if (!result.canProceed) return;
  await editForm(aiAutofill: result.autofill);
}
