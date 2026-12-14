import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';

import 'hospitality_api.dart';

class MobileImageUpload {
  const MobileImageUpload({
    required this.bytes,
    required this.filename,
    required this.contentType,
  });

  static const maxBytes = 10 * 1024 * 1024 - 64 * 1024;
  static const _contentTypes = {
    'image/jpeg',
    'image/png',
    'image/webp',
    'image/gif',
  };

  final Uint8List bytes;
  final String filename;
  final String contentType;

  static String? contentTypeFor({required String filename, String? mimeType}) {
    final normalizedMimeType = mimeType?.split(';').first.trim().toLowerCase();
    if (normalizedMimeType != null &&
        _contentTypes.contains(normalizedMimeType)) {
      return normalizedMimeType;
    }

    final extension = filename.contains('.')
        ? filename.split('.').last.toLowerCase()
        : '';
    return switch (extension) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'webp' => 'image/webp',
      'gif' => 'image/gif',
      _ => null,
    };
  }

  static Future<MobileImageUpload?> pickFromGallery({
    ImagePicker? picker,
  }) async {
    final file = await (picker ?? ImagePicker()).pickImage(
      source: ImageSource.gallery,
    );
    if (file == null) return null;

    final contentType = contentTypeFor(
      filename: file.name,
      mimeType: file.mimeType,
    );
    if (contentType == null) {
      throw const ApiFailure('Choose a JPEG, PNG, WebP, or GIF image.');
    }

    final length = await file.length();
    if (length <= 0) {
      throw const ApiFailure('The selected image is empty.');
    }
    if (length > maxBytes) {
      throw const ApiFailure('Images must be 10 MB or smaller.');
    }

    final bytes = await file.readAsBytes();
    if (bytes.length != length) {
      throw const ApiFailure(
        'The selected image could not be read completely.',
      );
    }

    return MobileImageUpload(
      bytes: bytes,
      filename: file.name,
      contentType: contentType,
    );
  }

  Future<dynamic> upload(
    HospitalityApi api, {
    required String tenant,
    required String path,
  }) => api.postMultipart(
    path,
    principal: ApiPrincipal.tenant,
    tenant: tenant,
    bytes: bytes,
    filename: filename,
    contentType: contentType,
  );
}
