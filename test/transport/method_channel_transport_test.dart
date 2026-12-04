import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_ausweisapp/flutter_ausweisapp.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const methods = MethodChannel('flutter_ausweisapp/methods');
  const events = EventChannel('flutter_ausweisapp/events');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late MethodChannelAusweisAppTransport transport;
  late List<String> calls;
  late List<Object?> arguments;
  MockStreamHandlerEventSink? sink;
  Future<Object?> Function(MethodCall call)? onCall;

  setUp(() {
    transport = MethodChannelAusweisAppTransport();
    calls = [];
    arguments = [];
    sink = null;
    onCall = null;
    messenger.setMockMethodCallHandler(methods, (call) async {
      calls.add(call.method);
      arguments.add(call.arguments);
      return onCall == null ? null : onCall!(call);
    });
    messenger.setMockStreamHandler(
      events,
      MockStreamHandler.inline(
        onListen: (arguments, eventSink) {
          calls.add('listen');
          sink = eventSink;
        },
        onCancel: (arguments) {
          calls.add('cancel');
          sink = null;
        },
      ),
    );
  });

  tearDown(() async {
    await transport.stop().catchError((_) {});
    messenger.setMockMethodCallHandler(methods, null);
    messenger.setMockStreamHandler(events, null);
  });

  Future<Object> captureError(Future<void> Function() body) async {
    try {
      await body();
    } catch (e) {
      return e;
    }
    fail('expected an error');
  }

  /// Native stop waits for the returned gate; every other call answers.
  Completer<void> holdStop() {
    final gate = Completer<void>();
    onCall = (call) async {
      if (call.method == 'stop') await gate.future;
      return null;
    };
    addTearDown(() {
      if (!gate.isCompleted) gate.complete();
    });
    return gate;
  }

  test('start subscribes to events before invoking start', () async {
    await transport.start();
    expect(calls, ['listen', 'start']);
  });

  test(
    'sequential start subscribes once and re-invokes idempotent native start',
    () async {
      await transport.start();
      await transport.start();
      expect(calls, ['listen', 'start', 'start']);
    },
  );

  test('concurrent start shares one in-flight native start', () async {
    final gate = Completer<void>();
    onCall = (_) => gate.future.then((_) => null);
    var firstDone = false;
    var secondDone = false;
    final first = transport.start().then((_) => firstDone = true);
    final second = transport.start().then((_) => secondDone = true);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(firstDone, isFalse);
    expect(secondDone, isFalse);
    gate.complete();
    await Future.wait([first, second]);
    expect(calls, ['listen', 'start']);
  });

  test('start after disconnect subscribes and starts again', () async {
    await transport.start();
    final next = transport.events.first;
    sink!.success({'type': 'disconnected'});
    await next;
    await Future<void>.delayed(Duration.zero);
    expect(calls, ['listen', 'start', 'cancel']);
    await transport.start();
    expect(calls, ['listen', 'start', 'cancel', 'listen', 'start']);
  });

  test('event channel error is forwarded as mapped exception', () async {
    await transport.start();
    final errors = <Object>[];
    final sub = transport.events.listen((_) {}, onError: errors.add);
    sink!.error(code: 'weird', message: 'native problem');
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();
    expect(errors, hasLength(1));
    final e = errors.single;
    expect(e, isA<AusweisAppTransportException>());
    expect((e as AusweisAppException).code, 'weird');
    expect(e.message, 'native problem');
  });

  test('stop invokes stop and releases the event subscription', () async {
    await transport.start();
    await transport.stop();
    expect(calls, ['listen', 'start', 'stop', 'cancel']);
  });

  test('failed start releases the event subscription', () async {
    onCall = (_) async =>
        throw PlatformException(code: 'start_failed', message: 'boom');
    await captureError(transport.start);
    expect(calls, ['listen', 'start', 'cancel']);
  });

  test('stop after a start that followed a stop invokes native stop', () async {
    await transport.start();
    await transport.stop();
    await transport.start();
    await transport.stop();
    expect(calls, [
      'listen',
      'start',
      'stop',
      'cancel',
      'listen',
      'start',
      'stop',
      'cancel',
    ]);
  });

  test('send passes the JSON string unchanged', () async {
    await transport.start();
    await transport.send('{"cmd":"GET_INFO"}');
    expect(calls.last, 'send');
    expect(arguments.last, '{"cmd":"GET_INFO"}');
  });

  test('message event becomes TransportMessage', () async {
    await transport.start();
    final next = transport.events.first;
    sink!.success({'type': 'message', 'json': '{"msg":"INFO"}'});
    final event = await next;
    expect(event, isA<TransportMessage>());
    expect((event as TransportMessage).json, '{"msg":"INFO"}');
  });

  test('disconnected event becomes TransportDisconnected', () async {
    await transport.start();
    final next = transport.events.first;
    sink!.success({'type': 'disconnected'});
    expect(await next, isA<TransportDisconnected>());
  });

  test('unknown event type is ignored', () async {
    await transport.start();
    final received = <TransportEvent>[];
    final errors = <Object>[];
    final sub = transport.events.listen(received.add, onError: errors.add);
    sink!.success({'type': 'x'});
    sink!.success({'type': 'disconnected'});
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();
    expect(received, hasLength(1));
    expect(received.single, isA<TransportDisconnected>());
    expect(errors, isEmpty);
  });

  test('isRunning returns the native value', () async {
    onCall = (_) async => true;
    expect(await transport.isRunning(), isTrue);
    onCall = (_) async => false;
    expect(await transport.isRunning(), isFalse);
  });

  test('code not_running maps to AusweisAppNotRunningException', () async {
    await transport.start();
    onCall = (_) async => throw PlatformException(code: 'not_running');
    final e = await captureError(() => transport.send('{}'));
    expect(e, isA<AusweisAppNotRunningException>());
    expect((e as AusweisAppException).code, 'not_running');
  });

  test('code start_failed maps to AusweisAppStartException', () async {
    onCall = (_) async =>
        throw PlatformException(code: 'start_failed', message: 'no service');
    final e = await captureError(transport.start);
    expect(e, isA<AusweisAppStartException>());
    expect((e as AusweisAppException).code, 'start_failed');
    expect(e.message, 'no service');
  });

  test(
    'any other code maps to AusweisAppTransportException with that code',
    () async {
      await transport.start();
      onCall = (_) async =>
          throw PlatformException(code: 'weird', message: 'something');
      final e = await captureError(() => transport.send('{}'));
      expect(e, isA<AusweisAppTransportException>());
      expect((e as AusweisAppException).code, 'weird');
      expect(e.message, 'something');
    },
  );

  test('exception text never contains the command', () async {
    await transport.start();
    onCall = (_) async => throw PlatformException(
      code: 'send_failed',
      message: 'transmit returned false',
    );
    final e = await captureError(
      () => transport.send('{"cmd":"SET_PIN","value":"123456"}'),
    );
    expect(e, isA<AusweisAppTransportException>());
    expect(e.toString(), isNot(contains('123456')));
    expect(e.toString(), contains('send_failed'));
  });

  test('events is a broadcast stream', () {
    expect(transport.events.isBroadcast, isTrue);
  });

  group('instances share the process-wide channel', () {
    const info = {'type': 'message', 'json': '{"msg":"INFO"}'};

    MethodChannelAusweisAppTransport another() {
      final other = MethodChannelAusweisAppTransport();
      addTearDown(() => other.stop().catchError((_) {}));
      return other;
    }

    test('a start waits for a stop of another instance and keeps the event '
        'subscription', () async {
      await transport.start();
      final gate = holdStop();
      final stopping = transport.stop();
      final other = another();
      final starting = other.start();
      await pumpEventQueue();
      expect(calls, ['listen', 'start', 'stop']);
      gate.complete();
      await stopping;
      await starting;
      expect(calls, ['listen', 'start', 'stop', 'start']);
      final next = other.events.first;
      sink!.success(info);
      expect((await next as TransportMessage).json, '{"msg":"INFO"}');
    });

    test('a start of another instance disconnects the running one', () async {
      await transport.start();
      final disconnected = transport.events.first;
      await another().start();
      expect(await disconnected, isA<TransportDisconnected>());
    });

    test('send of a replaced instance throws not_running without reaching '
        'the native side', () async {
      await transport.start();
      await another().start();
      calls.clear();
      expect(
        await captureError(() => transport.send('{"cmd":"GET_INFO"}')),
        isA<AusweisAppNotRunningException>(),
      );
      expect(calls, isEmpty);
    });

    test('a stopped instance gets no disconnect when another starts', () async {
      await transport.start();
      final received = <TransportEvent>[];
      transport.events.listen(received.add);
      await transport.stop();
      await another().start();
      await pumpEventQueue();
      expect(received, isEmpty);
    });

    test('a stop of an instance that another instance started after does not '
        'stop the SDK', () async {
      await transport.start();
      final other = another();
      await other.start();
      await transport.stop();
      expect(calls, ['listen', 'start', 'start']);
      final next = other.events.first;
      sink!.success(info);
      expect((await next as TransportMessage).json, '{"msg":"INFO"}');
    });

    test('a stop during a start that waits for an earlier stop fails that '
        'start before it reaches the native side', () async {
      await transport.start();
      final gate = holdStop();
      final firstStop = transport.stop();
      final starting = expectLater(
        transport.start(),
        throwsA(
          isA<AusweisAppStartException>().having(
            (e) => e.code,
            'code',
            'start_failed',
          ),
        ),
      );
      final secondStop = transport.stop();
      gate.complete();
      await firstStop;
      await secondStop;
      await starting;
      expect(calls, ['listen', 'start', 'stop', 'cancel']);
    });
  });

  group('a native stop that does not answer', () {
    const limit = Duration(milliseconds: 100);

    setUp(() {
      transport = MethodChannelAusweisAppTransport(stopHangLimit: limit);
    });

    Matcher restartRequired<T extends AusweisAppException>() =>
        isA<T>().having((e) => e.code, 'code', 'restart_required');

    test('start fails at once with restart_required once the stop hangs past '
        'the limit', () async {
      await transport.start();
      holdStop();
      unawaited(transport.stop().catchError((_) {}));
      await Future<void>.delayed(limit * 2);

      final watch = Stopwatch()..start();
      final error = await captureError(transport.start);
      expect(error, restartRequired<AusweisAppStartException>());
      expect(watch.elapsed, lessThan(limit));
      // No second native start while the old SDK has not shut down.
      expect(calls.where((c) => c == 'start'), hasLength(1));
    });

    test(
      'a start during a younger stop waits and fails at the limit',
      () async {
        await transport.start();
        holdStop();
        unawaited(transport.stop().catchError((_) {}));

        final watch = Stopwatch()..start();
        final error = await captureError(transport.start);
        expect(error, restartRequired<AusweisAppStartException>());
        expect(watch.elapsed, greaterThan(limit ~/ 2));
      },
    );

    test('stop fails with restart_required at the limit', () async {
      await transport.start();
      holdStop();

      final error = await captureError(transport.stop);
      expect(error, restartRequired<AusweisAppTransportException>());
    });

    test('a second stop during the hang fails at once', () async {
      await transport.start();
      holdStop();
      unawaited(transport.stop().catchError((_) {}));
      await Future<void>.delayed(limit * 2);

      final watch = Stopwatch()..start();
      final error = await captureError(transport.stop);
      expect(error, restartRequired<AusweisAppTransportException>());
      expect(watch.elapsed, lessThan(limit));
    });

    test('another instance cannot start during the hang either', () async {
      await transport.start();
      holdStop();
      unawaited(transport.stop().catchError((_) {}));
      await Future<void>.delayed(limit * 2);

      final other = MethodChannelAusweisAppTransport(stopHangLimit: limit);
      addTearDown(() => other.stop().catchError((_) {}));
      final error = await captureError(other.start);
      expect(error, restartRequired<AusweisAppStartException>());
    });

    test(
      'a late answer of the native stop lets the next start through',
      () async {
        await transport.start();
        final gate = holdStop();
        unawaited(transport.stop().catchError((_) {}));
        await Future<void>.delayed(limit * 2);
        expect(
          await captureError(transport.start),
          restartRequired<AusweisAppStartException>(),
        );

        gate.complete();
        await pumpEventQueue();
        await transport.start();
        expect(calls.last, 'start');

        final next = transport.events.first;
        sink!.success({'type': 'message', 'json': '{"msg":"INFO"}'});
        expect((await next as TransportMessage).json, '{"msg":"INFO"}');
      },
    );

    test(
      'a stop that answers before the limit causes no restart_required',
      () async {
        await transport.start();
        final gate = holdStop();
        final stopping = transport.stop();
        final starting = transport.start();
        await Future<void>.delayed(limit ~/ 2);
        gate.complete();

        await stopping;
        await starting;
        expect(calls.last, 'start');
      },
    );

    /// Every native stop answers only after [delay]; every other call at
    /// once.
    void slowStops(Duration delay) {
      onCall = (call) async {
        if (call.method == 'stop') await Future<void>.delayed(delay);
        return null;
      };
    }

    test('a stop during a slow stop shares it and does not fail', () async {
      await transport.start();
      // The first native stop answers when the gate opens; any further one
      // only after 0.7 * limit, which would cross the limit behind it.
      final gate = Completer<void>();
      var stops = 0;
      onCall = (call) async {
        if (call.method == 'stop') {
          await (++stops == 1
              ? gate.future
              : Future<void>.delayed(limit * 0.7));
        }
        return null;
      };
      addTearDown(() {
        if (!gate.isCompleted) gate.complete();
      });
      final first = transport.stop();
      await pumpEventQueue();
      final second = transport.stop();
      await Future<void>.delayed(limit * 0.7);
      gate.complete();

      await first;
      await second;
      expect(calls.where((c) => c == 'stop'), hasLength(1));
    });

    test(
      'a start behind two stops does not fail with restart_required',
      () async {
        await transport.start();
        slowStops(limit * 0.7);
        unawaited(transport.stop());
        await Future<void>.delayed(limit * 0.5);
        unawaited(transport.stop());

        await transport.start();
        expect(calls.last, 'start');
      },
    );

    test('a stop during the hang queues no further native stop', () async {
      await transport.start();
      final gate = holdStop();
      unawaited(transport.stop().catchError((_) {}));
      await Future<void>.delayed(limit * 2);

      expect(
        await captureError(transport.stop),
        restartRequired<AusweisAppTransportException>(),
      );
      gate.complete();
      await pumpEventQueue();
      expect(calls.where((c) => c == 'stop'), hasLength(1));
    });
  });
}
