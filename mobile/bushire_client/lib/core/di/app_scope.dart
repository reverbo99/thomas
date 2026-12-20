import 'package:flutter/material.dart';

import '../../data/api/api_client.dart';
import '../../data/repositories/booking_repository.dart';
import '../../data/repositories/coaster_repository.dart';
import '../auth/session_controller.dart';

/// Shared services for the Special Hire module (single [ApiClient]).
class AppServices {
  AppServices({
    required this.authRepository,
    required this.apiClient,
    required this.coasterRepository,
    required this.bookingRepository,
  });

  /// Unified session controller (exposes `currentUser`, `getProfile`,
  /// `updateProfile` used by the ported Special Hire screens).
  final SessionController authRepository;
  final ApiClient apiClient;
  final CoasterRepository coasterRepository;
  final BookingRepository bookingRepository;
}

/// Inherited lookup for [AppServices].
class AppScope extends InheritedWidget {
  const AppScope({
    super.key,
    required this.services,
    required super.child,
  });

  final AppServices services;

  static AppServices of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope not found in widget tree');
    return scope!.services;
  }

  static AppServices? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<AppScope>()?.services;
  }

  @override
  bool updateShouldNotify(AppScope oldWidget) =>
      services != oldWidget.services;
}
