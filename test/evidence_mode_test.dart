import 'package:flutter_test/flutter_test.dart';
import 'package:nerdmaxxing_client/screens/evidence/submit_evidence_screen.dart';

void main() {
  test('selects text evidence from the verification type', () {
    expect(
      evidenceModeForVerification('text', const []),
      EvidenceMode.text,
    );
  });

  test('selects image upload from the verification type', () {
    expect(
      evidenceModeForVerification('image_upload', const []),
      EvidenceMode.image,
    );
  });

  test('verification type takes precedence over allowed evidence types', () {
    expect(
      evidenceModeForVerification('text', const ['IMAGE_UPLOAD']),
      EvidenceMode.text,
    );
  });

  test('uses allowed evidence types when verification type is generic', () {
    expect(
      evidenceModeForVerification('SELF_REPORTED', const ['IMAGE_UPLOAD']),
      EvidenceMode.image,
    );
  });
}
