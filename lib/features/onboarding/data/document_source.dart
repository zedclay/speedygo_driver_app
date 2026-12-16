import 'dart:developer' as developer;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:speedygo_driver_app/core/constants/app_strings.dart';
import 'package:speedygo_driver_app/core/design_system/driver_tokens.dart';

class PickedDocument {
  const PickedDocument({
    required this.bytes,
    required this.filename,
    required this.mimeType,
  });

  final Uint8List bytes;
  final String filename;

  /// `application/pdf`, `image/jpeg` or `image/png` (backend allow-list).
  final String mimeType;
}

class DocumentPickerUnavailable implements Exception {
  const DocumentPickerUnavailable();
}

/// How the driver captures an onboarding / profile document.
enum DocumentCaptureSource {
  camera,
  gallery,
  files,
}

/// Abstraction over the platform camera / gallery / file pickers.
abstract class DocumentSource {
  /// Prefer [pickFrom] with an explicit source from the capture sheet.
  Future<PickedDocument?> pick();

  Future<PickedDocument?> pickFrom(DocumentCaptureSource source);
}

/// Professional chooser: take a photo, pick from gallery, or choose a PDF/image.
Future<DocumentCaptureSource?> showDocumentCaptureSheet(BuildContext context) {
  return showModalBottomSheet<DocumentCaptureSource>(
    context: context,
    showDragHandle: true,
    backgroundColor: DriverTokens.surface,
    builder: (ctx) {
      final theme = Theme.of(ctx);
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Text(
                  AppStrings.uploadCaptureTitle,
                  key: const Key('driver-document-capture-title'),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  AppStrings.uploadCaptureSubtitle,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: DriverTokens.textSecondary,
                  ),
                ),
              ),
              ListTile(
                key: const Key('driver-document-capture-camera'),
                leading: const Icon(Icons.photo_camera_outlined),
                title: Text(AppStrings.uploadCaptureCamera),
                subtitle: Text(AppStrings.uploadCaptureCameraHint),
                onTap: () => Navigator.pop(ctx, DocumentCaptureSource.camera),
              ),
              ListTile(
                key: const Key('driver-document-capture-gallery'),
                leading: const Icon(Icons.photo_library_outlined),
                title: Text(AppStrings.uploadCaptureGallery),
                subtitle: Text(AppStrings.uploadCaptureGalleryHint),
                onTap: () => Navigator.pop(ctx, DocumentCaptureSource.gallery),
              ),
              ListTile(
                key: const Key('driver-document-capture-files'),
                leading: const Icon(Icons.upload_file_outlined),
                title: Text(AppStrings.uploadCaptureFiles),
                subtitle: Text(AppStrings.uploadCaptureFilesHint),
                onTap: () => Navigator.pop(ctx, DocumentCaptureSource.files),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// Production picker — camera, gallery, or Files (PDF / JPEG / PNG).
///
/// Requires a **full app rebuild** after adding the native plugins (hot restart
/// is not enough — otherwise [MissingPluginException] surfaces as unavailable).
class PlatformDocumentSource implements DocumentSource {
  PlatformDocumentSource({ImagePicker? imagePicker})
      : _images = imagePicker ?? ImagePicker();

  final ImagePicker _images;

  static const _allowedExtensions = ['pdf', 'png', 'jpg', 'jpeg'];

  @override
  Future<PickedDocument?> pick() => pickFrom(DocumentCaptureSource.files);

  @override
  Future<PickedDocument?> pickFrom(DocumentCaptureSource source) async {
    switch (source) {
      case DocumentCaptureSource.camera:
        return _pickImage(ImageSource.camera);
      case DocumentCaptureSource.gallery:
        return _pickImage(ImageSource.gallery);
      case DocumentCaptureSource.files:
        return _pickFiles();
    }
  }

  Future<PickedDocument?> _pickImage(ImageSource source) async {
    try {
      final shot = await _images.pickImage(
        source: source,
        imageQuality: 92,
        maxWidth: 2400,
        requestFullMetadata: false,
      );
      if (shot == null) return null;
      final bytes = await shot.readAsBytes();
      if (bytes.isEmpty) return null;
      final name = shot.name.isNotEmpty
          ? shot.name
          : 'document_${DateTime.now().millisecondsSinceEpoch}.jpg';
      return PickedDocument(
        bytes: bytes,
        filename: name,
        mimeType: _mimeForFilename(name),
      );
    } on MissingPluginException catch (e) {
      developer.log('image_picker missing: $e', name: 'DocumentSource');
      throw const DocumentPickerUnavailable();
    } catch (e, st) {
      developer.log(
        'image_picker failed: $e',
        name: 'DocumentSource',
        stackTrace: st,
      );
      throw const DocumentPickerUnavailable();
    }
  }

  Future<PickedDocument?> _pickFiles() async {
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: _allowedExtensions,
      );
      if (files.isEmpty) return null;
      final file = files.first;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return null;
      final filename = file.name.isNotEmpty
          ? file.name
          : 'document_${DateTime.now().millisecondsSinceEpoch}.bin';
      return PickedDocument(
        bytes: bytes,
        filename: filename,
        mimeType: _mimeForFilename(filename),
      );
    } on MissingPluginException catch (e) {
      developer.log('file_picker missing: $e', name: 'DocumentSource');
      throw const DocumentPickerUnavailable();
    } catch (e, st) {
      developer.log(
        'file_picker failed: $e',
        name: 'DocumentSource',
        stackTrace: st,
      );
      throw const DocumentPickerUnavailable();
    }
  }

  static String _mimeForFilename(String filename) {
    final lower = filename.toLowerCase();
    if (lower.endsWith('.pdf')) return 'application/pdf';
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) {
      return 'image/jpeg';
    }
    return 'image/jpeg';
  }
}

class UnavailableDocumentSource implements DocumentSource {
  const UnavailableDocumentSource();

  @override
  Future<PickedDocument?> pick() async =>
      throw const DocumentPickerUnavailable();

  @override
  Future<PickedDocument?> pickFrom(DocumentCaptureSource source) async =>
      throw const DocumentPickerUnavailable();
}

class FakeDocumentSource implements DocumentSource {
  FakeDocumentSource(this.document);

  PickedDocument? document;
  int pickCount = 0;
  DocumentCaptureSource? lastSource;

  @override
  Future<PickedDocument?> pick() async {
    pickCount += 1;
    return document;
  }

  @override
  Future<PickedDocument?> pickFrom(DocumentCaptureSource source) async {
    lastSource = source;
    pickCount += 1;
    return document;
  }
}

final documentSourceProvider = Provider<DocumentSource>(
  (ref) => PlatformDocumentSource(),
);
