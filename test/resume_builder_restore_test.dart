import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_ui/Reusable_Designs/resumebuilder_ui.dart';

void main() {
  test('a finished resume refills the builder boxes it came from', () {
    final state = builderStateFromSavedFields(<String, dynamic>{
      'template': 'emily',
      'completedAt': '2026-12-09T10:00:00.000Z',
      'fields': [
        {'index': 1, 'value': 'Juan Dela Cruz'},
        {'index': 3, 'value': 'San Rafael, Montalban'},
      ],
      'applicantEssentials': {'education': 'College graduate'},
    });
    expect(state['template'], 'emily');
    expect(state['draftUpdatedAt'], '2026-12-09T10:00:00.000Z');
    expect(state['editedText'], ['Juan Dela Cruz', null, 'San Rafael, Montalban']);
    expect(state['applicantEssentials'], {'education': 'College graduate'});
  });

  test('nothing saved means nothing to restore', () {
    expect(builderStateFromSavedFields(<String, dynamic>{}), isEmpty);
    expect(
      builderStateFromSavedFields(<String, dynamic>{'fields': [{'label': 'x'}]}),
      isEmpty,
    );
  });
}
