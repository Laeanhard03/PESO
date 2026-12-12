import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_services/peso_api_client.dart';

void main() {
  test('profile extraction request body marks local processing explicitly', () {
    final body = PesoApiClient.profileExtractionRequestBody(
      rawText: 'Education: Senior High School',
      artifacts: const [],
      artifactIds: const ['artifact-7'],
      persist: false,
      localOnly: true,
    );

    expect(body, {
      'rawText': 'Education: Senior High School',
      'artifacts': <Map<String, dynamic>>[],
      'artifactIds': ['artifact-7'],
      'persist': false,
      'localOnly': true,
    });
  });
}
