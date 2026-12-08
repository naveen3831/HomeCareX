import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import '../../core/services/profile_photo_service.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/user_avatar.dart';

class EditProfileScreen extends StatefulWidget {
  final String? initialName;
  final String? initialEmail;
  final String? initialPhone;
  final String? initialAvatarUrl;
  final bool autoSubmit;
  final AvatarSourcePicker? onPickPhoto;

  const EditProfileScreen({
    super.key,
    this.initialName,
    this.initialEmail,
    this.initialPhone,
    this.initialAvatarUrl,
    this.autoSubmit = true,
    this.onPickPhoto,
  });

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  late final TextEditingController _nameController;
  late final TextEditingController _emailController;
  late final TextEditingController _phoneController;

  late String _currentBaseName;
  late String _currentBaseEmail;
  late String _currentBasePhone;
  String? _currentBaseAvatarUrl;

  String? _avatarUrl;
  Uint8List? _pendingAvatarBytes;
  bool _isUploadingPhoto = false;
  bool _isSaving = false;
  String? _errorMessage;
  String? _successMessage;

  @override
  void initState() {
    super.initState();
    _currentBaseName = widget.initialName ?? 'TATUKULA EDUKONDALU';
    _currentBaseEmail = widget.initialEmail ?? 'tatukulaedukondalu@gmail.com';
    _currentBasePhone = widget.initialPhone ?? '8346167714';
    _currentBaseAvatarUrl = widget.initialAvatarUrl;

    _nameController = TextEditingController(text: _currentBaseName);
    _emailController = TextEditingController(text: _currentBaseEmail);
    _phoneController = TextEditingController(text: _currentBasePhone);
    _avatarUrl = _currentBaseAvatarUrl;

    _nameController.addListener(_onFieldChanged);
    _emailController.addListener(_onFieldChanged);
    _phoneController.addListener(_onFieldChanged);
  }

  void _onFieldChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  bool get _isDirty {
    return _nameController.text.trim() != _currentBaseName.trim() ||
        _emailController.text.trim() != _currentBaseEmail.trim() ||
        _phoneController.text.trim() != _currentBasePhone.trim() ||
        _avatarUrl != _currentBaseAvatarUrl;
  }

  String _getInitials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return 'TE';
    if (parts.length == 1) {
      final w = parts[0];
      return (w.length >= 2 ? w.substring(0, 2) : w).toUpperCase();
    }
    return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
  }

  void _reset() {
    setState(() {
      _nameController.text = _currentBaseName;
      _emailController.text = _currentBaseEmail;
      _phoneController.text = _currentBasePhone;
      _avatarUrl = _currentBaseAvatarUrl;
      _errorMessage = null;
      _successMessage = null;
    });
  }

  Future<void> _showAddPhotoSheet() async {
    final hasPhoto =
        (_avatarUrl != null && _avatarUrl!.isNotEmpty) ||
        _pendingAvatarBytes != null;
    final action = await ProfilePhotoService.showPhotoSourceSheet(
      context,
      hasPhoto: hasPhoto,
    );
    if (!mounted || action == null) return;

    switch (action) {
      case ProfilePhotoAction.camera:
        await _pickAndUploadPhoto(ImageSource.camera);
        break;
      case ProfilePhotoAction.gallery:
        await _pickAndUploadPhoto(ImageSource.gallery);
        break;
      case ProfilePhotoAction.remove:
        await _removePhoto();
        break;
    }
  }

  Future<void> _pickAndUploadPhoto(ImageSource source) async {
    setState(() {
      _errorMessage = null;
      _successMessage = null;
    });

    PickedAvatarFile? picked;
    try {
      picked = await (widget.onPickPhoto != null
          ? widget.onPickPhoto!(source)
          : ProfilePhotoService.pickAvatar(source));
    } on AvatarPickException catch (e) {
      if (mounted) setState(() => _errorMessage = e.message);
      return;
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = e.toString().replaceAll('Exception: ', ''));
      }
      return;
    }

    if (!mounted || picked == null) return;

    if (!widget.autoSubmit) {
      setState(() {
        _pendingAvatarBytes = picked!.bytes;
        _successMessage = 'Photo selected.';
      });
      return;
    }

    final previousUrl = _avatarUrl;
    setState(() {
      _pendingAvatarBytes = picked!.bytes;
      _isUploadingPhoto = true;
    });

    final auth = context.read<AuthProvider>();
    final ok = await auth.uploadAvatar(
      picked.bytes,
      mimeType: picked.mimeType,
    );
    if (!mounted) return;

    if (ok) {
      final uploadedUrl = auth.user?.avatarUrl;
      if (previousUrl != null && previousUrl == uploadedUrl) {
        await NetworkImage(uploadedUrl!).evict();
        if (!mounted) return;
      }
      setState(() {
        _pendingAvatarBytes = null;
        _isUploadingPhoto = false;
        _avatarUrl = uploadedUrl;
        _currentBaseAvatarUrl = uploadedUrl;
        _successMessage = 'Profile photo updated.';
      });
    } else {
      setState(() {
        _pendingAvatarBytes = null;
        _isUploadingPhoto = false;
        _errorMessage =
            auth.errorMessage ?? 'Could not upload profile photo. Please try again.';
      });
    }
  }

  Future<void> _removePhoto() async {
    setState(() {
      _errorMessage = null;
      _successMessage = null;
    });

    if (!widget.autoSubmit) {
      setState(() {
        _avatarUrl = null;
        _pendingAvatarBytes = null;
        _successMessage = 'Photo removed.';
      });
      return;
    }

    setState(() => _isUploadingPhoto = true);
    final auth = context.read<AuthProvider>();
    final ok = await auth.removeAvatar();
    if (!mounted) return;

    if (ok) {
      setState(() {
        _isUploadingPhoto = false;
        _avatarUrl = null;
        _currentBaseAvatarUrl = null;
        _pendingAvatarBytes = null;
        _successMessage = 'Profile photo removed.';
      });
    } else {
      setState(() {
        _isUploadingPhoto = false;
        _errorMessage =
            auth.errorMessage ?? 'Could not remove profile photo. Please try again.';
      });
    }
  }

  Future<void> _handleSave() async {
    final name = _nameController.text.trim();
    final email = _emailController.text.trim();
    final rawPhone = _phoneController.text.trim();

    setState(() {
      _errorMessage = null;
      _successMessage = null;
    });

    if (name.isEmpty) {
      setState(() => _errorMessage = 'Please enter your full name.');
      return;
    }

    if (email.isEmpty || !email.contains('@')) {
      setState(() => _errorMessage = 'Please enter a valid email address.');
      return;
    }

    // Clean phone number: remove non-digits, strip country code +91 / 91 if 12 digits
    String cleanPhone = rawPhone.replaceAll(RegExp(r'\D'), '');
    if (cleanPhone.startsWith('91') && cleanPhone.length == 12) {
      cleanPhone = cleanPhone.substring(2);
    }

    if (cleanPhone.isNotEmpty && cleanPhone.length != 10) {
      setState(() => _errorMessage = 'Phone number must be a 10-digit mobile number.');
      return;
    }

    setState(() => _isSaving = true);

    try {
      if (widget.autoSubmit) {
        final auth = context.read<AuthProvider>();
        final success = await auth.updateProfile(
          name: name,
          email: email,
          phone: cleanPhone,
          avatarUrl: _avatarUrl,
        );
        if (!success && auth.errorMessage != null) {
          throw Exception(auth.errorMessage);
        }
      }

      if (mounted) {
        setState(() {
          _isSaving = false;
          _currentBaseName = name;
          _currentBaseEmail = email;
          _currentBasePhone = cleanPhone;
          _currentBaseAvatarUrl = _avatarUrl;
          _phoneController.text = cleanPhone;
          _successMessage = 'Profile updated successfully.';
        });

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Row(
              children: [
                Icon(Icons.check_circle_rounded, color: Colors.white, size: 20),
                SizedBox(width: 8),
                Text('Profile updated successfully'),
              ],
            ),
            backgroundColor: Color(0xFF059669),
            duration: Duration(milliseconds: 1800),
            behavior: SnackBarBehavior.floating,
          ),
        );

        // Auto-navigate back after 500ms so user immediately sees updated ProfileScreen
        await Future.delayed(const Duration(milliseconds: 500));
        if (mounted) {
          Navigator.of(context).pop(true);
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isSaving = false;
          _errorMessage = e.toString().replaceAll('Exception: ', '');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final initials = _getInitials(_nameController.text);

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: Color(0xFF1E1B2E), size: 22),
          onPressed: () => Navigator.of(context).pop(true),
        ),
        titleSpacing: 0,
        title: const Text(
          'Edit profile',
          style: TextStyle(
            fontSize: 16.5,
            fontWeight: FontWeight.w700,
            color: Color(0xFF1E1B2E),
          ),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Subtitle
              const Text(
                'Update your photo, name, email and phone.',
                style: TextStyle(
                  fontSize: 12.5,
                  color: Color(0xFF64748B),
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 18),

              // Status Error Banner
              if (_errorMessage != null) ...[
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 14),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFFECACA)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.error_outline_rounded, color: Color(0xFFDC2626), size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _errorMessage!,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFF991B1B),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              // Status Success Banner
              if (_successMessage != null) ...[
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 14),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  decoration: BoxDecoration(
                    color: const Color(0xFFECFDF5),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFA7F3D0)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.check_circle_rounded, color: Color(0xFF059669), size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _successMessage!,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFF065F46),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              // Card Container matching web screenshot
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: const Color(0xFFF1F5F9), width: 1.2),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF1E1B2E).withValues(alpha: 0.04),
                      blurRadius: 14,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Profile Photo Row
                    Row(
                      children: [
                        // Avatar Circle
                        UserAvatarCircle(
                          size: 56,
                          initials: initials,
                          pendingBytes: _pendingAvatarBytes,
                          avatarUrl: _avatarUrl,
                          backgroundColor: const Color(0xFF3B49DF),
                          fontSize: 20,
                          isLoading: _isUploadingPhoto,
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF3B49DF).withValues(alpha: 0.25),
                              blurRadius: 8,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        const SizedBox(width: 16),
                        // Photo Details & Add Photo Button
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Profile photo',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF1E1B2E),
                                ),
                              ),
                              const SizedBox(height: 2),
                              const Text(
                                'JPG, PNG or WebP, up to 2 MB.',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                              const SizedBox(height: 8),
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFF1E1B2E),
                                  side: const BorderSide(color: Color(0xFFE2E8F0)),
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  minimumSize: const Size(0, 34),
                                ),
                                onPressed: (_isUploadingPhoto || _isSaving)
                                    ? null
                                    : _showAddPhotoSheet,
                                icon: const Icon(Icons.camera_alt_outlined, size: 15, color: Color(0xFF64748B)),
                                label: Text(
                                  _isUploadingPhoto
                                      ? 'Uploading...'
                                      : ((_avatarUrl != null && _avatarUrl!.isNotEmpty) ||
                                              _pendingAvatarBytes != null)
                                          ? 'Change photo'
                                          : 'Add photo',
                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 22),

                    // 1. FULL NAME FIELD
                    _buildFieldLabel('FULL NAME'),
                    const SizedBox(height: 6),
                    _buildInputField(
                      controller: _nameController,
                      hint: 'Your full name',
                    ),
                    const SizedBox(height: 16),

                    // 2. EMAIL FIELD
                    _buildFieldLabel('EMAIL'),
                    const SizedBox(height: 6),
                    _buildInputField(
                      controller: _emailController,
                      hint: 'name@example.com',
                      keyboardType: TextInputType.emailAddress,
                    ),
                    const SizedBox(height: 16),

                    // 3. PHONE (optional) FIELD
                    _buildFieldLabel('PHONE (optional)'),
                    const SizedBox(height: 6),
                    _buildInputField(
                      controller: _phoneController,
                      hint: '10-digit mobile number',
                      keyboardType: TextInputType.phone,
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      '10-digit mobile number. Leave blank to remove it.',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: Color(0xFF64748B),
                      ),
                    ),
                    const SizedBox(height: 26),

                    // 4. SAVE CHANGES BUTTON
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _isDirty ? const Color(0xFF4338CA) : const Color(0xFF9399EE),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: (_isSaving || _isUploadingPhoto) ? null : _handleSave,
                        icon: _isSaving
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                              )
                            : const Icon(Icons.check_rounded, size: 18),
                        label: Text(
                          _isSaving ? 'Saving...' : 'Save changes',
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),

                    // 5. RESET BUTTON
                    Center(
                      child: TextButton(
                        onPressed: _reset,
                        style: TextButton.styleFrom(
                          foregroundColor: const Color(0xFF64748B),
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        ),
                        child: const Text(
                          'Reset',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFieldLabel(String label) {
    return Text(
      label,
      style: const TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.8,
        color: Color(0xFF64748B),
      ),
    );
  }

  Widget _buildInputField({
    required TextEditingController controller,
    required String hint,
    TextInputType keyboardType = TextInputType.text,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: TextField(
        controller: controller,
        keyboardType: keyboardType,
        style: const TextStyle(
          fontSize: 14,
          color: Color(0xFF1E1B2E),
          fontWeight: FontWeight.w500,
        ),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
        ),
      ),
    );
  }
}
