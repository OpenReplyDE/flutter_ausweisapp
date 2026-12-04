/// Transport over a Flutter MethodChannel and EventChannel.
library;

import 'dart:async';

import 'package:flutter/services.dart';

import '../errors.dart';
import 'transport.dart';

/// Talks to the native plugin code. Only strings cross the channel.
///
/// The channels and the SDK exist once per process, so every instance shares
/// one event subscription and waits for a stop of any instance before it
/// starts. Only one instance uses the SDK at a time. A start of another
/// instance takes the SDK over: the instance that used it before receives a
/// [TransportDisconnected], unless it was stopped, and its [send] throws
/// `AusweisAppNotRunningException`. A [stop] of a replaced instance does not
/// stop the SDK.
class MethodChannelAusweisAppTransport implements AusweisAppTransport {
  /// [stopHangLimit] is how long a native stop may stay without an answer
  /// before [start] and [stop] fail with the code `restart_required`.
  MethodChannelAusweisAppTransport({
    Duration stopHangLimit = const Duration(seconds: 10),
  }) : _stopHangLimit = stopHangLimit;

  static const _methods = MethodChannel('flutter_ausweisapp/methods');
  static const _eventChannel = EventChannel('flutter_ausweisapp/events');

  /// The one subscription to the event channel.
  static StreamSubscription<dynamic>? _subscription;

  /// The instance that started last. It receives the events, and only it may
  /// send to and stop the SDK. Null once the subscription is released.
  static MethodChannelAusweisAppTransport? _owner;

  /// The native stop in flight, of any instance. A stop while one is in
  /// flight shares it instead of invoking another: no native start can come
  /// between the two, because every start waits for this stop.
  static Future<void>? _stopping;

  /// Counts the starts and stops of all instances. A stop or failed start
  /// releases the subscription only if no later start or stop came after it.
  static int _calls = 0;

  /// When the native stop in flight was invoked; null while none is.
  static DateTime? _nativeStopSince;

  static const _restartRequired =
      'The AusweisApp SDK did not shut down. Restart the app to use the eID '
      'again.';

  final Duration _stopHangLimit;

  final StreamController<TransportEvent> _controller =
      StreamController<TransportEvent>.broadcast();
  Future<void>? _starting;

  /// Whether this instance has become the owner and not been stopped since.
  /// Only such an instance is told that another one took the SDK over.
  bool _active = false;

  /// Counts the calls of [stop] on this instance, so that a start that is
  /// still waiting for an earlier stop gives up.
  int _stops = 0;

  @override
  Stream<TransportEvent> get events => _controller.stream;

  @override
  Future<void> start() {
    // Concurrent callers share one in-flight start. Native start is itself
    // idempotent, so no "already started" state is kept here.
    return _starting ??= _start().whenComplete(() => _starting = null);
  }

  Future<void> _start() async {
    final call = ++_calls;
    final stops = _stops;
    try {
      // A stop that is still in flight would end this start natively, and
      // its release would remove this start's event subscription. The last
      // check and the native start run without a gap, so no stop can slip
      // in between. A native stop that does not answer within
      // [_stopHangLimit] keeps the old SDK running, so the SDK cannot start
      // again before the app restarts.
      for (var stopping = _stopping; stopping != null; stopping = _stopping) {
        if (!await _awaitStop(stopping)) {
          throw const AusweisAppStartException(
            'restart_required',
            _restartRequired,
          );
        }
      }
      if (_stops != stops) {
        throw const AusweisAppStartException(
          'start_failed',
          'The start was cancelled by stop.',
        );
      }
      _takeOver();
      // Subscribe first so no early message is lost.
      _subscription ??= _eventChannel.receiveBroadcastStream().listen(
        _onEvent,
        onError: _onError,
      );
      await _invoke<void>('start');
    } catch (_) {
      if (call == _calls) await _release();
      rethrow;
    }
  }

  /// Stops the SDK, unless another instance has started it after this one;
  /// then it only ends a start of this instance that is still waiting.
  ///
  /// A native stop already in flight is shared, not repeated. Fails with
  /// `restart_required` once that native stop has not answered within
  /// [_stopHangLimit]; the native stop goes on, and later starts keep
  /// waiting for it.
  @override
  Future<void> stop() {
    _stops++;
    _active = false;
    final owner = _owner;
    if (owner != null && !identical(owner, this)) return Future<void>.value();
    final stopping = _stopping ?? _beginNativeStop();
    final remaining = _hangRemaining();
    if (remaining <= Duration.zero) {
      stopping.ignore();
      return Future<void>.error(
        const AusweisAppTransportException(
          'restart_required',
          _restartRequired,
        ),
      );
    }
    return stopping.timeout(
      remaining,
      onTimeout: () => throw const AusweisAppTransportException(
        'restart_required',
        _restartRequired,
      ),
    );
  }

  /// Invokes the native stop and keeps it in [_stopping] until it answers.
  static Future<void> _beginNativeStop() {
    final stopping = _stop(++_calls);
    _stopping = stopping;
    stopping.whenComplete(() {
      if (identical(_stopping, stopping)) _stopping = null;
    }).ignore();
    return stopping;
  }

  static Future<void> _stop(int call) async {
    try {
      _nativeStopSince = DateTime.now();
      await _invoke<void>('stop');
    } finally {
      _nativeStopSince = null;
      if (call == _calls) await _release();
    }
  }

  /// How much of [_stopHangLimit] the native stop in flight has left; the
  /// whole limit while none is.
  Duration _hangRemaining() {
    final since = _nativeStopSince;
    if (since == null) return _stopHangLimit;
    return _stopHangLimit - DateTime.now().difference(since);
  }

  /// Waits for [stopping] within what is left of [_stopHangLimit]. Returns
  /// false if the native stop in flight did not answer in time.
  Future<bool> _awaitStop(Future<void> stopping) async {
    final remaining = _hangRemaining();
    if (remaining <= Duration.zero) return false;
    try {
      await stopping.timeout(remaining);
    } on TimeoutException {
      return false;
    } on Object {
      // Reported to whoever called that stop.
    }
    return true;
  }

  /// Throws `AusweisAppNotRunningException` without reaching the SDK if
  /// another instance has taken the SDK over.
  @override
  Future<void> send(String json) {
    final owner = _owner;
    if (owner != null && !identical(owner, this)) {
      return Future<void>.error(const AusweisAppNotRunningException());
    }
    return _invoke<void>('send', json);
  }

  /// Makes this instance the owner. An active instance that owned the SDK
  /// before learns that it lost it.
  void _takeOver() {
    final previous = _owner;
    if (previous != null && !identical(previous, this) && previous._active) {
      previous._active = false;
      previous._controller.add(const TransportDisconnected());
    }
    _owner = this;
    _active = true;
  }

  @override
  Future<bool> isRunning() async => await _invoke<bool>('isRunning') ?? false;

  static Future<void> _release() async {
    _owner = null;
    final subscription = _subscription;
    _subscription = null;
    await subscription?.cancel();
  }

  static void _onEvent(dynamic event) {
    final owner = _owner;
    if (owner == null || event is! Map) return;
    switch (event['type']) {
      case 'message':
        final json = event['json'];
        if (json is String) owner._controller.add(TransportMessage(json));
      case 'disconnected':
        owner._controller.add(const TransportDisconnected());
        // The native side is gone; the next start subscribes again.
        unawaited(_release());
    }
  }

  static void _onError(Object error) {
    _owner?._controller.addError(_map(error));
  }

  static Future<T?> _invoke<T>(String method, [Object? arguments]) async {
    try {
      return await _methods.invokeMethod<T>(method, arguments);
    } on PlatformException catch (e) {
      throw _map(e);
    }
  }

  static AusweisAppException _map(Object error) {
    if (error is! PlatformException) {
      return const AusweisAppTransportException(
        'transport_error',
        'Unexpected transport error.',
      );
    }
    final message = error.message ?? '';
    return switch (error.code) {
      'not_running' => const AusweisAppNotRunningException(),
      'start_failed' ||
      'timeout' ||
      'api_level' => AusweisAppStartException(error.code, message),
      _ => AusweisAppTransportException(error.code, message),
    };
  }
}
