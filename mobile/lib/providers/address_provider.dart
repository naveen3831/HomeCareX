import 'package:flutter/material.dart';
import '../core/models/address_model.dart';
import '../core/services/api_service.dart';
import '../core/constants/api_constants.dart';
import '../core/services/storage_service.dart';
import '../core/utils/provider_lookup.dart';

class AddressProvider extends ChangeNotifier {
  List<CustomerAddress> _addresses = _defaultSeedAddresses();
  String? _selectedAddressId = 'seed-addr-1';
  bool _isLoading = false;
  bool _isFetching = false;
  bool syncRemote = true;
  bool _isInitialized = false;

  AddressProvider() {
    _initializeAddresses();
  }

  static List<CustomerAddress> _defaultSeedAddresses() {
    return [
      CustomerAddress(
        id: 'seed-addr-1',
        label: 'Home',
        house: '000000',
        street: 'Image Garden Road',
        area: 'Ayyappa Society Colony',
        city: 'Hyderabad',
        state: 'Telangana',
        pincode: '500081',
        isDefault: true,
      ),
    ];
  }

  List<CustomerAddress> get addresses => List.unmodifiable(_addresses);
  bool get isLoading => _isLoading;
  String? get selectedAddressId => _selectedAddressId;

  CustomerAddress? get selectedAddress {
    if (_addresses.isEmpty) return null;
    if (_selectedAddressId != null) {
      final match = _addresses.where((a) => a.id == _selectedAddressId);
      if (match.isNotEmpty) return match.first;
    }
    final defaultMatch = _addresses.where((a) => a.isDefault);
    if (defaultMatch.isNotEmpty) return defaultMatch.first;
    return _addresses.first;
  }

  Future<void> _initializeAddresses() async {
    if (!syncRemote) return;
    if (_isInitialized) return;
    _isInitialized = true;

    try {
      final cached = await StorageService.getAddresses();
      final savedId = await StorageService.getSelectedAddressId();
      if (cached.isNotEmpty) {
        _addresses = cached.map((a) => CustomerAddress.fromJson(a)).toList();
      }
      if (savedId != null) {
        _selectedAddressId = savedId;
      }
      notifyListeners();
    } catch (e) {
      debugPrint('[AddressProvider] init error: $e');
    }
  }

  Future<void> _persistAddresses() async {
    try {
      await StorageService.saveAddresses(_addresses.map((a) => a.toJson()).toList());
      if (_selectedAddressId != null) {
        await StorageService.saveSelectedAddressId(_selectedAddressId!);
      }
    } catch (e) {
      debugPrint('[AddressProvider] persist error: $e');
    }
  }

  Future<void> fetchAddresses({bool silent = false}) async {
    if (!syncRemote) return;
    if (_isFetching) return;
    _isFetching = true;
    var changed = false;
    if (!silent) {
      _isLoading = true;
      notifyListeners();
    }

    try {
      final res = await ApiService.get(ApiConstants.addresses);
      if (res != null && res is Map && res['addresses'] is List) {
        final list = (res['addresses'] as List)
            .map((item) => CustomerAddress.fromJson(Map<String, dynamic>.from(item as Map)))
            .toList();
        if (list.isNotEmpty) {
          final prevJson = _addresses.map((a) => a.toJson()).toList();
          final nextJson = list.map((a) => a.toJson()).toList();
          if (!jsonDataEquals(prevJson, nextJson)) {
            _addresses = list;
            changed = true;
            await _persistAddresses();
          }
          final defaultAddr = list.where((a) => a.isDefault);
          if (defaultAddr.isNotEmpty &&
              _selectedAddressId != defaultAddr.first.id) {
            _selectedAddressId = defaultAddr.first.id;
            changed = true;
            await _persistAddresses();
          }
        }
      }
    } catch (e) {
      debugPrint('[AddressProvider] fetchAddresses error: $e');
    } finally {
      _isFetching = false;
      if (!silent) {
        _isLoading = false;
      }
      if (!silent || changed) {
        notifyListeners();
      }
    }
  }

  Future<void> selectAddress(String id) async {
    _selectedAddressId = id;
    for (int i = 0; i < _addresses.length; i++) {
      final isCurrent = _addresses[i].id == id;
      if (_addresses[i].isDefault != isCurrent) {
        _addresses[i] = _addresses[i].copyWith(isDefault: isCurrent);
      }
    }
    notifyListeners();
    await _persistAddresses();

    if (syncRemote) {
      try {
        await ApiService.patch('${ApiConstants.addresses}/$id', {'isDefault': true});
      } catch (e) {
        debugPrint('[AddressProvider] selectAddress remote error: $e');
      }
    }
  }

  Future<void> addAddress(CustomerAddress address) async {
    await upsertAddress(address, isEdit: false);
  }

  Future<void> upsertAddress(
    CustomerAddress address, {
    bool isEdit = false,
  }) async {
    final shouldDefault = address.isDefault || _addresses.isEmpty;
    final normalized = address.copyWith(isDefault: shouldDefault);

    final updated = <CustomerAddress>[];
    var replaced = false;
    for (final existing in _addresses) {
      if (existing.id == normalized.id) {
        updated.add(normalized);
        replaced = true;
      } else {
        updated.add(shouldDefault ? existing.copyWith(isDefault: false) : existing);
      }
    }
    if (!replaced && !isEdit) {
      updated.add(normalized);
    }

    _addresses = updated;
    if (shouldDefault) {
      _selectedAddressId = normalized.id;
    }
    notifyListeners();
    await _persistAddresses();
  }

  Future<bool> deleteAddress(String id) async {
    try {
      if (syncRemote) {
        await ApiService.delete('${ApiConstants.addresses}/$id');
      }
      _addresses = _addresses.where((a) => a.id != id).toList();
      if (_selectedAddressId == id) {
        final def = _addresses.where((a) => a.isDefault);
        _selectedAddressId =
            def.isNotEmpty ? def.first.id : (_addresses.isNotEmpty ? _addresses.first.id : null);
      }
      notifyListeners();
      await _persistAddresses();
      return true;
    } catch (e) {
      debugPrint('[AddressProvider] deleteAddress error: $e');
      return false;
    }
  }

  void reset() {
    _addresses = _defaultSeedAddresses();
    _selectedAddressId = 'seed-addr-1';
    _isLoading = false;
    StorageService.saveAddresses(const []);
    notifyListeners();
  }
}

