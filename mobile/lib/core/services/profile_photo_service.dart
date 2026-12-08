import 'dart:convert';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

enum ProfilePhotoAction { camera, gallery, remove }

class PickedAvatarFile {
  final Uint8List bytes;
  final String mimeType;

  const PickedAvatarFile({
    required this.bytes,
    required this.mimeType,
  });
}

class AvatarPickException implements Exception {
  final String message;

  const AvatarPickException(this.message);

  @override
  String toString() => message;
}

typedef AvatarSourcePicker = Future<PickedAvatarFile?> Function(ImageSource source);

/// Picks, validates, and normalizes customer profile photos before uploading
/// to the backend / Cloudinary endpoint (`POST /customer/profile/avatar`).
class ProfilePhotoService {
  static const int maxAvatarBytes = 2 * 1024 * 1024;
  static final ImagePicker _defaultPicker = ImagePicker();

  @visibleForTesting
  static AvatarSourcePicker? testPicker;

  /// Sniffs JPG, PNG, or WebP from file magic bytes, matching backend validation.
  static String? sniffImageMimeType(Uint8List bytes) {
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return 'image/jpeg';
    }
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0D &&
        bytes[5] == 0x0A &&
        bytes[6] == 0x1A &&
        bytes[7] == 0x0A) {
      return 'image/png';
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 && // R
        bytes[1] == 0x49 && // I
        bytes[2] == 0x46 && // F
        bytes[3] == 0x46 && // F
        bytes[8] == 0x57 && // W
        bytes[9] == 0x45 && // E
        bytes[10] == 0x42 && // B
        bytes[11] == 0x50) {
      // P
      return 'image/webp';
    }
    return null;
  }

  /// Opens camera or gallery, normalizes unsupported or oversized raster images
  /// when needed, and returns validated bytes + exact MIME type (or null if canceled).
  static Future<PickedAvatarFile?> pickAvatar(ImageSource source) async {
    final override = testPicker;
    if (override != null) {
      final result = await override(source);
      if (result == null) return null;
      return prepareAvatarBytes(result.bytes);
    }

    try {
      final picked = await _defaultPicker.pickImage(
        source: source,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 85,
        requestFullMetadata: false,
      );
      if (picked == null) return null;

      final bytes = await picked.readAsBytes();
      return await prepareAvatarBytes(bytes);
    } on PlatformException catch (e) {
      throw AvatarPickException(_friendlyPlatformError(e, source));
    } on AvatarPickException {
      rethrow;
    } catch (e) {
      debugPrint('[ProfilePhotoService] pickAvatar error: $e');
      throw AvatarPickException(
        source == ImageSource.camera
            ? 'Could not open camera. Please try again.'
            : 'Could not open photo gallery. Please try again.',
      );
    }
  }

  /// Validates magic bytes + 2 MB limit, downscaling/re-encoding as PNG if needed.
  static Future<PickedAvatarFile> prepareAvatarBytes(Uint8List bytes) async {
    if (bytes.isEmpty) {
      throw const AvatarPickException('Selected image is empty.');
    }

    final detectedMime = sniffImageMimeType(bytes);
    if (detectedMime != null && bytes.length <= maxAvatarBytes) {
      return PickedAvatarFile(bytes: bytes, mimeType: detectedMime);
    }

    for (final targetWidth in [768, 512, 384]) {
      final encoded = await _reencodeAsPng(bytes, targetWidth: targetWidth);
      if (encoded != null && encoded.length <= maxAvatarBytes) {
        return PickedAvatarFile(bytes: encoded, mimeType: 'image/png');
      }
    }

    if (detectedMime == null) {
      throw const AvatarPickException(
        'Only JPG, PNG, and WebP images are allowed.',
      );
    }
    throw const AvatarPickException(
      'Image exceeds the 2 MB limit. Please choose a smaller photo.',
    );
  }

  static Future<Uint8List?> _reencodeAsPng(
    Uint8List sourceBytes, {
    required int targetWidth,
  }) async {
    ui.Codec? codec;
    ui.Image? image;
    try {
      codec = await ui.instantiateImageCodec(
        sourceBytes,
        targetWidth: targetWidth,
      );
      final frame = await codec.getNextFrame();
      image = frame.image;
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      return byteData?.buffer.asUint8List();
    } catch (_) {
      return null;
    } finally {
      image?.dispose();
      codec?.dispose();
    }
  }

  /// Decodes an inline `data:image/...;base64,...` URL into raw bytes if valid.
  static Uint8List? decodeDataUriBytes(String? url) {
    if (url == null || !url.startsWith('data:')) return null;
    final commaIdx = url.indexOf(',');
    if (commaIdx <= 0 || commaIdx >= url.length - 1) return null;
    try {
      return base64Decode(url.substring(commaIdx + 1));
    } catch (_) {
      return null;
    }
  }

  static String _friendlyPlatformError(
    PlatformException error,
    ImageSource source,
  ) {
    switch (error.code) {
      case 'camera_access_denied':
        return 'Camera permission was denied. Please enable Camera access in device settings.';
      case 'photo_access_denied':
        return 'Gallery permission was denied. Please allow photo access in device settings.';
      case 'no_available_camera':
        return 'No camera is available on this device.';
      default:
        return source == ImageSource.camera
            ? 'Could not capture photo from camera. Please try again.'
            : 'Could not pick photo from gallery. Please try again.';
    }
  }

  /// Opens a shared bottom sheet for picking camera, gallery, or removing the photo.
  static Future<ProfilePhotoAction?> showPhotoSourceSheet(
    BuildContext context, {
    required bool hasPhoto,
    String cameraTitle = 'Take Photo',
    String galleryTitle = 'Choose from Gallery',
    String removeTitle = 'Remove Photo',
  }) {
    return showModalBottomSheet<ProfilePhotoAction>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Change Profile Photo',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF1E1B2E),
                ),
              ),
              const SizedBox(height: 16),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.camera_alt_outlined,
                    color: Color(0xFF3B82F6),
                  ),
                ),
                title: Text(
                  cameraTitle,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: const Text('Use your device camera'),
                onTap: () => Navigator.pop(ctx, ProfilePhotoAction.camera),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0EEFF),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.photo_library_outlined,
                    color: Color(0xFF6366F1),
                  ),
                ),
                title: Text(
                  galleryTitle,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: const Text('Pick from your photos (JPG, PNG, WebP)'),
                onTap: () => Navigator.pop(ctx, ProfilePhotoAction.gallery),
              ),
              if (hasPhoto)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEF2F2),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.delete_outline_rounded,
                      color: Color(0xFFDC2626),
                    ),
                  ),
                  title: Text(
                    removeTitle,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      color: Color(0xFFDC2626),
                    ),
                  ),
                  onTap: () => Navigator.pop(ctx, ProfilePhotoAction.remove),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
