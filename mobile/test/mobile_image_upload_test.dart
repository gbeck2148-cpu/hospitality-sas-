import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/mobile_image_upload.dart';

void main() {
  test('image upload recognizes supported MIME types and extensions', () {
    expect(
      MobileImageUpload.contentTypeFor(
        filename: 'menu-photo',
        mimeType: 'IMAGE/WEBP',
      ),
      'image/webp',
    );
    expect(
      MobileImageUpload.contentTypeFor(filename: 'PHOTO.JPEG'),
      'image/jpeg',
    );
    expect(
      MobileImageUpload.contentTypeFor(filename: 'avatar.png'),
      'image/png',
    );
    expect(
      MobileImageUpload.contentTypeFor(filename: 'animated.gif'),
      'image/gif',
    );
  });

  test('image upload rejects unsupported and non-image file types', () {
    expect(MobileImageUpload.contentTypeFor(filename: 'photo.heic'), isNull);
    expect(
      MobileImageUpload.contentTypeFor(
        filename: 'document.pdf',
        mimeType: 'application/pdf',
      ),
      isNull,
    );
  });
}
