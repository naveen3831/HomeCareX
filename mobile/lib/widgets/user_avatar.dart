import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../core/services/profile_photo_service.dart';

/// Displays a circular profile photo (pending upload bytes, Cloudinary/HTTP URL,
/// or data URI) with a clean fallback to user initials and optional upload spinner.
class UserAvatarCircle extends StatelessWidget {
  final double size;
  final Uint8List? pendingBytes;
  final String? avatarUrl;
  final String initials;
  final Color backgroundColor;
  final double fontSize;
  final BoxBorder? border;
  final List<BoxShadow>? boxShadow;
  final bool isLoading;
  final int cacheWidth;

  const UserAvatarCircle({
    super.key,
    required this.size,
    required this.initials,
    this.pendingBytes,
    this.avatarUrl,
    this.backgroundColor = const Color(0xFF3B49DF),
    this.fontSize = 20,
    this.border,
    this.boxShadow,
    this.isLoading = false,
    this.cacheWidth = 180,
  });

  Widget _buildInitials() {
    return Text(
      initials,
      style: TextStyle(
        fontSize: fontSize,
        fontWeight: FontWeight.bold,
        color: Colors.white,
        letterSpacing: 0.5,
      ),
    );
  }

  Widget _buildImageContent(double innerSize) {
    if (pendingBytes != null && pendingBytes!.isNotEmpty) {
      return ClipOval(
        child: Image.memory(
          pendingBytes!,
          width: innerSize,
          height: innerSize,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (_, __, ___) => _buildInitials(),
        ),
      );
    }

    final url = avatarUrl?.trim();
    if (url == null || url.isEmpty) {
      return _buildInitials();
    }

    final dataBytes = ProfilePhotoService.decodeDataUriBytes(url);
    if (dataBytes != null && dataBytes.isNotEmpty) {
      return ClipOval(
        child: Image.memory(
          dataBytes,
          width: innerSize,
          height: innerSize,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (_, __, ___) => _buildInitials(),
        ),
      );
    }

    return ClipOval(
      child: Image.network(
        url,
        width: innerSize,
        height: innerSize,
        cacheWidth: cacheWidth,
        gaplessPlayback: true,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _buildInitials(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final borderInset = border?.dimensions.horizontal ?? 0;
    final innerSize = (size - borderInset).clamp(16.0, size).toDouble();

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: backgroundColor,
        shape: BoxShape.circle,
        border: border,
        boxShadow: boxShadow,
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Center(child: _buildImageContent(innerSize)),
          if (isLoading)
            ClipOval(
              child: Container(
                width: innerSize,
                height: innerSize,
                color: Colors.black.withValues(alpha: 0.45),
                child: const Center(
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
