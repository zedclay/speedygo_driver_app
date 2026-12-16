import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:speedygo_driver_app/features/onboarding/data/document_source.dart';

void main() {
  test('FakeDocumentSource records capture source', () async {
    final fake = FakeDocumentSource(
      PickedDocument(
        bytes: Uint8List.fromList([1, 2, 3]),
        filename: 'id.jpg',
        mimeType: 'image/jpeg',
      ),
    );
    final doc = await fake.pickFrom(DocumentCaptureSource.camera);
    expect(doc?.filename, 'id.jpg');
    expect(fake.lastSource, DocumentCaptureSource.camera);
    expect(fake.pickCount, 1);
  });

  test('UnavailableDocumentSource throws for any source', () async {
    const source = UnavailableDocumentSource();
    expect(
      () => source.pickFrom(DocumentCaptureSource.gallery),
      throwsA(isA<DocumentPickerUnavailable>()),
    );
  });
}
