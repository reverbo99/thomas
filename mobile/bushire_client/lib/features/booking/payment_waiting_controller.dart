import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../data/api/api_exception.dart';
import '../../data/models/booking.dart';

/// Polls `GET /api/client/bookings/{id}/status` until Paid / Fail / Cancel /
/// timeout, with a manual "I've paid — check now" action.
class PaymentWaitingController extends ChangeNotifier {
  PaymentWaitingController({
    required Future<BookingStatus> Function() fetchStatus,
    this.pollInterval = const Duration(seconds: 4),
    this.backoffAfter = const Duration(seconds: 60),
    this.backoffInterval = const Duration(seconds: 8),
    this.maxDuration = const Duration(minutes: 3),
  }) : _fetchStatus = fetchStatus;

  final Future<BookingStatus> Function() _fetchStatus;
  final Duration pollInterval;
  final Duration backoffAfter;
  final Duration backoffInterval;
  final Duration maxDuration;

  BookingStatus? _status;
  bool _polling = false;
  bool _timedOut = false;
  bool _checking = false;
  String? _error;
  int _attempts = 0;
  DateTime? _startedAt;
  Timer? _timer;
  bool _disposed = false;

  BookingStatus? get status => _status;
  bool get polling => _polling;
  bool get timedOut => _timedOut;
  bool get checking => _checking;
  String? get error => _error;
  int get attempts => _attempts;

  bool get isPaid => _status?.isPaid ?? false;
  bool get isResaved => _status?.isResaved ?? false;
  bool get isFailed => _status?.isFailed ?? false;
  bool get isTerminal => isPaid || isResaved || isFailed;

  void start() {
    if (_polling || _disposed) return;
    _polling = true;
    _timedOut = false;
    _startedAt ??= DateTime.now();
    _attempts = 0;
    _scheduleNext(const Duration(seconds: 2));
    _notify();
  }

  void _scheduleNext(Duration delay) {
    _timer?.cancel();
    if (!_polling || _disposed) return;
    _timer = Timer(delay, _tick);
  }

  Future<void> _tick() async {
    if (!_polling || _disposed) return;
    final started = _startedAt ??= DateTime.now();
    final elapsed = DateTime.now().difference(started);
    if (elapsed > maxDuration) {
      _polling = false;
      _timedOut = true;
      _timer?.cancel();
      _notify();
      return;
    }
    _attempts++;
    final ok = await _checkOnce();
    if (_disposed || !_polling) return;
    if (ok && isTerminal) {
      _polling = false;
      _timer?.cancel();
      _notify();
      return;
    }
    final next = elapsed > backoffAfter ? backoffInterval : pollInterval;
    _scheduleNext(next);
  }

  Future<bool> _checkOnce() async {
    try {
      final result = await _fetchStatus();
      if (_disposed) return false;
      _status = result;
      _error = null;
      _notify();
      return true;
    } on ApiException catch (e) {
      if (_disposed) return false;
      _error = e.message;
      _notify();
      return false;
    } catch (e) {
      if (_disposed) return false;
      _error = e.toString().replaceFirst('Exception: ', '');
      _notify();
      return false;
    }
  }

  /// Manual status check ("I've paid — check now").
  Future<void> checkNow() async {
    if (_checking || _disposed) return;
    _checking = true;
    _error = null;
    _notify();
    final ok = await _checkOnce();
    if (_disposed) return;
    _checking = false;
    if (ok && isTerminal) {
      _polling = false;
      _timer?.cancel();
    }
    _notify();
  }

  /// Resumes polling after returning from a redirect-based gateway.
  void resume() {
    if (isTerminal || _disposed) return;
    _startedAt = DateTime.now();
    _timedOut = false;
    start();
  }

  void stop() {
    _polling = false;
    _timer?.cancel();
    _timer = null;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }
}
