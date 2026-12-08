import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

/// Safe optional provider lookup helpers so screens connected to global
/// MultiProvider can still be pumped standalone in isolated widget tests.
extension OptionalProviderExtension on BuildContext {
  T? maybeWatch<T>() {
    try {
      return watch<T>();
    } catch (_) {
      return null;
    }
  }

  T? maybeRead<T>() {
    try {
      return read<T>();
    } catch (_) {
      return null;
    }
  }
}

/// Zero-allocation structural comparison used by background/silent provider
/// syncs to avoid rebuilding widgets or serializing giant JSON strings when
/// server responses match existing state.
bool jsonDataEquals(dynamic a, dynamic b) {
  if (identical(a, b)) return true;
  if (a == null || b == null) return a == b;
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (!b.containsKey(entry.key)) return false;
      if (!jsonDataEquals(entry.value, b[entry.key])) return false;
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!jsonDataEquals(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is List || b is List || a is Map || b is Map) return false;
  return a == b;
}
