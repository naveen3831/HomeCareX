import 'package:flutter/foundation.dart';
import '../core/models/user_model.dart';
import '../core/services/api_service.dart';
import '../core/services/push_notification_service.dart';
import '../core/services/storage_service.dart';
import '../core/constants/api_constants.dart';

class AuthProvider extends ChangeNotifier {
  static final UserModel defaultCustomer = UserModel(
    id: 'customer_default',
    name: 'TATUKULA EDUKONDALU',
    email: 'tatukulaedukondalu@gmail.com',
    phone: '8346167714',
    role: 'customer',
    referralCode: 'HOMECAREX10',
  );

  UserModel? _user = StorageService.isLoggedOutSync() ? null : defaultCustomer;
  bool _isLoading = false;
  String? _errorMessage;
  Future<void>? _checkAuthFuture;
  late final Future<void> _initFuture;
  int _userMutationEpoch = 0;

  UserModel? get user => _user;
  bool get isAuthenticated => _user != null;
  bool get isPartner => _user?.role.toLowerCase() == 'partner';
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  Future<void> ensureInitialized() => _initFuture;

  void setUser(UserModel? user) {
    _userMutationEpoch++;
    _user = user;
    notifyListeners();
  }

  void syncUserFromJson(Map<String, dynamic> userJson) {
    _userMutationEpoch++;
    _user = UserModel.fromJson(userJson);
    notifyListeners();
  }

  Future<void> syncPartnerContact({
    required String name,
    required String phone,
  }) async {
    final existing = _user;
    if (existing == null) return;
    _userMutationEpoch++;
    _user = UserModel(
      id: existing.id,
      name: name.trim().isNotEmpty ? name.trim() : existing.name,
      email: existing.email,
      phone: phone.trim().isNotEmpty ? phone.trim() : existing.phone,
      role: existing.role,
      avatarUrl: existing.avatarUrl,
      referralCode: existing.referralCode,
    );
    await StorageService.saveUser(_user!);
    notifyListeners();
  }

  Map<String, dynamic> _extractProfileMap(Map res) {
    return res['profile'] is Map
        ? Map<String, dynamic>.from(res['profile'] as Map)
        : Map<String, dynamic>.from(res);
  }

  UserModel _buildUpdatedUser(
    Map<String, dynamic> profileMap, {
    bool preserveAvatarIfMissing = false,
  }) {
    final merged = Map<String, dynamic>.from(profileMap);
    final existing = _user;
    if (existing != null) {
      if ((merged['id'] == null || merged['id'].toString().isEmpty) &&
          (merged['_id'] == null || merged['_id'].toString().isEmpty) &&
          existing.id.isNotEmpty) {
        merged['id'] = existing.id;
      }
      if (merged['role'] == null || merged['role'].toString().isEmpty) {
        merged['role'] = existing.role;
      }
      if ((merged['referralCode'] == null ||
              merged['referralCode'].toString().isEmpty) &&
          existing.referralCode != null) {
        merged['referralCode'] = existing.referralCode;
      }
      if (preserveAvatarIfMissing &&
          !merged.containsKey('avatar') &&
          !merged.containsKey('avatarUrl') &&
          existing.avatarUrl != null) {
        merged['avatarUrl'] = existing.avatarUrl;
      }
    }
    return UserModel.fromJson(merged);
  }

  AuthProvider() {
    _initFuture = _initUser();
  }

  Future<void> _initUser() async {
    final startEpoch = _userMutationEpoch;
    try {
      final loggedOut = await StorageService.isLoggedOut();
      if (loggedOut) {
        if (_userMutationEpoch == startEpoch) {
          _user = null;
          notifyListeners();
        }
        return;
      }

      final cached = await StorageService.getUser();
      final token = await StorageService.getToken();
      final refreshToken = await StorageService.getRefreshToken();
      final tokenRole = ApiService.getTokenRole(token);

      if (_userMutationEpoch == startEpoch) {
        if (cached != null &&
            (tokenRole == null ||
                cached.role.toLowerCase() == tokenRole.toLowerCase())) {
          _user = cached;
        } else if (tokenRole != null) {
          _user = UserModel(
            id: ApiService.getTokenSubject(token) ?? '',
            name: '',
            email: '',
            phone: '',
            role: tokenRole,
          );
        } else if (cached != null) {
          _user = cached;
        } else {
          _user = defaultCustomer;
        }
        notifyListeners();
      }

      final hasToken = (token != null && token.isNotEmpty) ||
          (refreshToken != null && refreshToken.isNotEmpty);
      if (hasToken) {
        await checkAuth();
      }
    } catch (_) {}
  }

  Future<void> checkAuth() {
    final inFlight = _checkAuthFuture;
    if (inFlight != null) {
      return inFlight;
    }

    final future = () async {
      try {
        var token = await StorageService.getToken();
        final refreshToken = await StorageService.getRefreshToken();
        final isLoggedOut = await StorageService.isLoggedOut();

        if (isLoggedOut) {
          if (_user != null) {
            _user = null;
            notifyListeners();
          }
          return;
        }

        if ((token == null ||
                token.isEmpty ||
                ApiService.isTokenExpiringSoon(token)) &&
            refreshToken != null &&
            refreshToken.isNotEmpty) {
          await ApiService.refreshSession();
          token = await StorageService.getToken();
        }

        if (token == null || token.isEmpty) {
          if (_user == null) {
            notifyListeners();
          }
          return;
        }

        final checkEpoch = _userMutationEpoch;
        final tokenRole = ApiService.getTokenRole(token);
        final partnerSession =
            tokenRole != null ? tokenRole.toLowerCase() == 'partner' : isPartner;

        final endpoint =
            partnerSession ? ApiConstants.partnerProfile : ApiConstants.profile;
        final res = await ApiService.get(endpoint);
        if (res is Map) {
          if (await StorageService.isLoggedOut() ||
              checkEpoch != _userMutationEpoch) {
            return;
          }
          final profileMap = _extractProfileMap(res);
          // Preserve role and subject id if partner profile omits them
          if (partnerSession &&
              (profileMap['role'] == null ||
                  profileMap['role'].toString().isEmpty)) {
            profileMap['role'] = 'partner';
          }
          if ((profileMap['id'] == null || profileMap['id'].toString().isEmpty) &&
              (profileMap['_id'] == null ||
                  profileMap['_id'].toString().isEmpty)) {
            final sub = ApiService.getTokenSubject(token);
            if (sub != null && sub.isNotEmpty) {
              profileMap['id'] = sub;
            }
          }
          _user = _buildUpdatedUser(profileMap);
          await StorageService.saveUser(_user!);
          notifyListeners();
        }
      } catch (e) {
        debugPrint('[AuthProvider] checkAuth error: $e');
      } finally {
        _checkAuthFuture = null;
      }
    }();

    _checkAuthFuture = future;
    return future;
  }

  Future<void> _persistAuthSession(Map res, {bool fetchProfileIfMissing = true}) async {
    final token = res['token'] ?? res['accessToken'];
    final refreshToken = res['refreshToken'];
    if (token == null) return;

    await StorageService.setLoggedOut(false);
    await StorageService.saveToken(token.toString());
    if (refreshToken != null && refreshToken.toString().isNotEmpty) {
      await StorageService.saveRefreshToken(refreshToken.toString());
    }
    if (res['user'] != null) {
      _userMutationEpoch++;
      _user = UserModel.fromJson(Map<String, dynamic>.from(res['user']));
      await StorageService.saveUser(_user!);
    } else if (fetchProfileIfMissing) {
      await checkAuth();
    }
  }

  Future<bool> login(String email, String password) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final trimmed = email.trim();
      final cleanPhone = trimmed.replaceAll(RegExp(r'[\s\(\)\-\+]'), '').replaceFirst(RegExp(r'^91'), '');
      final isPhone = RegExp(r'^[6-9]\d{9}$').hasMatch(cleanPhone);
      final identifierToSend = isPhone ? cleanPhone : trimmed.toLowerCase();

      final res = await ApiService.post(ApiConstants.login, {
        'email': identifierToSend,
        'password': password,
      });

      if (res is Map) {
        final token = res['token'] ?? res['accessToken'];
        if (token != null) {
          await _persistAuthSession(res, fetchProfileIfMissing: true);
          _isLoading = false;
          notifyListeners();
          return true;
        }
      }

      final err = ApiService.lastError ?? 'Invalid email/phone or password. Please try again.';
      throw Exception(err);
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> register({
    required String name,
    required String email,
    required String phone,
    required String password,
    String? referralCode,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final body = {
        'name': name.trim(),
        'email': email.trim().toLowerCase(),
        'phone': phone.trim(),
        'password': password,
        'role': 'customer',
      };
      if (referralCode != null && referralCode.trim().isNotEmpty) {
        body['referralCode'] = referralCode.trim().toUpperCase();
      }

      final res = await ApiService.post(ApiConstants.register, body);
      if (res is Map) {
        final token = res['token'] ?? res['accessToken'];
        if (token != null) {
          await _persistAuthSession(res, fetchProfileIfMissing: false);
          _isLoading = false;
          notifyListeners();
          return true;
        }
      }
      return await login(email, password);
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> registerPartner(Map<String, dynamic> partnerData) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final body = Map<String, dynamic>.from(partnerData);
      body['role'] = 'partner';
      final res = await ApiService.post(
        ApiConstants.register,
        body,
        timeout: const Duration(seconds: 30),
      );
      _isLoading = false;
      if (res != null) {
        notifyListeners();
        return true;
      }
      _errorMessage = ApiService.lastError ?? 'Partner registration failed. Please try again.';
      notifyListeners();
      return false;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> forgotPassword(String email) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await ApiService.post(ApiConstants.forgotPassword, {
        'email': email.trim().toLowerCase(),
      });
      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> resetPassword({
    required String email,
    required String otp,
    required String newPassword,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await ApiService.post(ApiConstants.resetPassword, {
        'email': email.trim().toLowerCase(),
        'otp': otp.trim(),
        'newPassword': newPassword,
      });
      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> _runAvatarMutation({
    required String signedOutMessage,
    required String defaultErrorMessage,
    required Future<dynamic> Function() request,
    required bool Function(UserModel user) isValidResult,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final token = await StorageService.getToken();
      if (token == null || token.trim().isEmpty || _user == null) {
        _errorMessage = signedOutMessage;
        return false;
      }
      if (isPartner) {
        _errorMessage = 'Profile photo upload is not available for partner accounts.';
        return false;
      }

      final res = await request();
      if (res is Map) {
        final updatedUser = _buildUpdatedUser(_extractProfileMap(res));
        if (isValidResult(updatedUser)) {
          _userMutationEpoch++;
          _user = updatedUser;
          await StorageService.saveUser(_user!);
          return true;
        }
      }

      _errorMessage = ApiService.lastError ?? defaultErrorMessage;
      return false;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> uploadAvatar(
    Uint8List bytes, {
    required String mimeType,
  }) =>
      _runAvatarMutation(
        signedOutMessage: 'Please sign in to upload a profile photo.',
        defaultErrorMessage: 'Failed to upload profile photo. Please try again.',
        request: () => ApiService.postBytes(
          ApiConstants.profileAvatar,
          bytes,
          contentType: mimeType,
          timeout: const Duration(seconds: 30),
        ),
        isValidResult: (u) => u.avatarUrl != null && u.avatarUrl!.isNotEmpty,
      );

  Future<bool> removeAvatar() => _runAvatarMutation(
        signedOutMessage: 'Please sign in to update your profile photo.',
        defaultErrorMessage: 'Failed to remove profile photo. Please try again.',
        request: () => ApiService.delete(ApiConstants.profileAvatar),
        isValidResult: (_) => true,
      );

  Future<bool> updateProfile({
    String? name,
    String? email,
    String? phone,
    String? avatarUrl,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final patch = <String, dynamic>{};
      if (name != null && name.trim().isNotEmpty) patch['name'] = name.trim();
      if (email != null && email.trim().isNotEmpty) patch['email'] = email.trim().toLowerCase();
      if (phone != null) patch['phone'] = phone.trim().isEmpty ? null : phone.trim();

      bool backendUpdated = false;
      final token = await StorageService.getToken();
      final tokenRole = ApiService.getTokenRole(token);
      final partnerSession =
          tokenRole != null ? tokenRole.toLowerCase() == 'partner' : isPartner;
      if (patch.isNotEmpty && token != null && token.trim().isNotEmpty) {
        try {
          final endpoint =
              partnerSession ? ApiConstants.partnerProfile : ApiConstants.profile;
          final payload = partnerSession
              ? <String, dynamic>{
                  if (patch['name'] != null) 'name': patch['name'],
                  if (patch['phone'] != null) 'phone': patch['phone'],
                }
              : patch;
          final res = await ApiService.patch(endpoint, payload);
          if (res is Map) {
            _userMutationEpoch++;
            _user = _buildUpdatedUser(
              _extractProfileMap(res),
              preserveAvatarIfMissing: true,
            );
            backendUpdated = true;
          } else if (ApiService.lastStatusCode != null &&
              ApiService.lastStatusCode! >= 400) {
            _errorMessage = ApiService.lastError ?? 'Failed to update profile.';
            _isLoading = false;
            notifyListeners();
            return false;
          }
        } catch (apiErr) {
          debugPrint('[AuthProvider] updateProfile API error: $apiErr');
        }
      }

      if (!backendUpdated) {
        final current = _user ?? defaultCustomer;
        _userMutationEpoch++;
        _user = UserModel(
          id: current.id,
          name: (name != null && name.trim().isNotEmpty) ? name.trim() : current.name,
          email: (email != null && email.trim().isNotEmpty) ? email.trim() : current.email,
          phone: phone != null ? phone.trim() : current.phone,
          role: current.role,
          avatarUrl: avatarUrl ?? current.avatarUrl,
          referralCode: current.referralCode,
        );
      }

      if (_user != null) {
        await StorageService.saveUser(_user!);
      }

      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> deleteAccount() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      if (!isPartner) {
        try {
          await ApiService.delete(ApiConstants.profile);
        } catch (e) {
          debugPrint('[AuthProvider] deleteAccount API error: $e');
        }
      }
      await logout();
      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<void> logout({bool revokeOnServer = true}) async {
    _userMutationEpoch++;
    final refreshToken = await StorageService.getRefreshToken();
    final fcmToken = await StorageService.getFcmToken();
    if (revokeOnServer) {
      await PushNotificationService.instance.unregisterTokenFromBackend();
    } else {
      await StorageService.saveFcmToken(null);
    }
    await StorageService.clearAuth();
    await StorageService.setLoggedOut(true);
    _user = null;
    notifyListeners();
    if (revokeOnServer &&
        ((refreshToken != null && refreshToken.isNotEmpty) ||
            (fcmToken != null && fcmToken.isNotEmpty))) {
      await ApiService.revokeSessionOnServer(
        refreshToken ?? '',
        fcmToken: fcmToken,
      );
    }
  }
}

