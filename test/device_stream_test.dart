// Copyright 2026 Mobilerun
// SPDX-License-Identifier: Apache-2.0

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart'
    show MediaStream, RTCVideoView;
import 'package:mobilerun_flutter/mobilerun_flutter.dart';
import 'package:mobilerun_flutter/src/core/stream_transports.dart'
    show ChannelState, PeerState, VideoStats;
import 'package:mobilerun_flutter/src/protocol/control_messages.dart';
import 'package:mobilerun_flutter/src/webrtc/webrtc_initializer.dart';

import 'support/harness.dart';

class _Video implements MediaStream {
  @override
  String get id => 'preview';
  @override
  String get ownerTag => 'remote';
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

// Disposal may have started in either the widget clock or runAsync. Drain
// both zones while waiting instead of blocking one on a future owned by the other.
Future<void> closeSession(
  WidgetTester tester,
  DeviceStreamSession session,
) async {
  var closed = false;
  final closing = session.close().whenComplete(() => closed = true);
  for (var i = 0; i < 20 && !closed; i++) {
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  }
  expect(closed, isTrue, reason: 'session cleanup must complete');
  await closing;
}

Future<void> mount(
  WidgetTester tester,
  Harness h, {
  bool hasControl = true,
  StreamLabels labels = const StreamLabels(),
  StreamOverlayBuilder placeholder = defaultStreamPlaceholder,
  StreamOverlayBuilder unavailable = defaultStreamUnavailable,
  StreamNavigationBuilder navigation = defaultStreamNavigation,
  Stream<bool>? connectivity,
}) async {
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await closeSession(tester, h.session);
  });
  await tester.pumpWidget(
    MaterialApp(
      home: Center(
        child: SizedBox(
          width: 400,
          height: 500,
          child: DeviceStream(
            session: h.session,
            connectivity: connectivity,
            hasControl: hasControl,
            labels: labels,
            placeholderBuilder: placeholder,
            unavailableBuilder: unavailable,
            navigationBuilder: navigation,
          ),
        ),
      ),
    ),
  );
  await tester.runAsync(pump);
  await tester.pump();
}

Future<ValueNotifier<String?>> mountState(
  WidgetTester tester,
  Harness h, {
  String? initial = 'stopped',
  Future<void> Function()? onResume,
  bool showResumeButton = true,
  bool showNavigation = true,
  StreamLabels labels = const StreamLabels(),
}) async {
  final state = ValueNotifier<String?>(initial);
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await closeSession(tester, h.session);
    state.dispose();
  });
  await tester.pumpWidget(
    MaterialApp(
      home: Center(
        child: SizedBox(
          width: 400,
          height: 500,
          child: ValueListenableBuilder<String?>(
            valueListenable: state,
            builder: (_, value, _) => DeviceStream(
              session: h.session,
              deviceState: value,
              onResume: onResume,
              showResumeButton: showResumeButton,
              showNavigation: showNavigation,
              labels: labels,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.runAsync(pump);
  await tester.pump();
  return state;
}

Future<void> exhaust(WidgetTester tester, Harness h) async {
  h.connector.failWith = StateError('offline');
  await tester.runAsync(() async {
    h.session.start();
    await pump();
  });
  for (var i = 0; i < 8 && h.session.status.value is! StreamUnavailable; i++) {
    await tester.runAsync(() => h.advance(30000));
  }
  await tester.pump();
  expect(h.session.status.value, isA<StreamUnavailable>());
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    // The cached initialization future must outlive each test's fake async zone.
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('FlutterWebRTC.Method'),
      (_) async => null,
    );
    // Native connectivity is external to widget tests; keep the initial route
    // optimistic and leave transition coverage to the lifecycle suite.
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/connectivity'),
      (_) async => ['wifi'],
    );
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/connectivity_status'),
      (_) async => null,
    );
    await ensureWebRtcInitialized();
  });

  var rendererCreates = 0;
  setUp(() {
    final semantics = binding.ensureSemantics();
    addTearDown(semantics.dispose);
    rendererCreates = 0;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('FlutterWebRTC.Method'),
      (call) async {
        if (call.method == 'createVideoRenderer') {
          rendererCreates++;
          return {'textureId': 1};
        }
        return null;
      },
    );
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('FlutterWebRTC.Event'),
      (_) async => null,
    );
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('FlutterWebRTC/Texture1'),
      (_) async => null,
    );
  });

  testWidgets('offline start and failed Retry both expose the Retry control', (
    tester,
  ) async {
    var tokens = 0;
    final h = Harness(
      credentials: (_) => StreamCredentials(
        url: 'wss://stream.test/s',
        tokenProvider: () async => 'fresh-${++tokens}',
      ),
    );
    h.connector.failWith = StateError('refused');
    h.session.setNetworkAvailable(false);
    h.session.start();
    await mount(tester, h, connectivity: const Stream<bool>.empty());
    expect(find.text('Retry'), findsOneWidget);
    expect(tokens, 0);
    await tester.tap(find.text('Retry'));
    await tester.runAsync(pump);
    await tester.pump();
    expect(tokens, 1);
    expect(h.connector.uris, hasLength(1));
    expect(h.errors.single.isFinal, isTrue);
    expect(find.text('Retry'), findsOneWidget);
    await tester.runAsync(() => h.advance(60000));
    await tester.pump();
    expect(tokens, 1);
    expect(h.connector.uris, hasLength(1));
  });

  testWidgets(
    'composite default text does not inherit host underline or font',
    (tester) async {
      final h = Harness();
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        await closeSession(tester, h.session);
      });
      await tester.pumpWidget(
        MaterialApp(
          home: DefaultTextStyle(
            style: const TextStyle(
              decoration: TextDecoration.underline,
              color: Colors.red,
              fontFamily: 'host-only',
            ),
            child: SizedBox(
              width: 400,
              height: 500,
              child: DeviceStream(
                session: h.session,
                placeholderBuilder: (_, _) => const Text('Isolated overlay'),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final style = DefaultTextStyle.of(
        tester.element(find.text('Isolated overlay')),
      ).style;
      expect(style.color, const StreamTokens().foreground);
      expect(style.fontFamily, isNull);
      expect(style.decoration, isNot(TextDecoration.underline));
    },
  );

  testWidgets('connecting labels, corner pill and optional navigation', (
    tester,
  ) async {
    final h = Harness(credentials: (_) => null);
    await mount(tester, h, labels: const StreamLabels(connecting: 'Starting'));
    expect(find.text('Starting'), findsOneWidget);
    expect(find.byType(StreamStatusPill), findsOneWidget);
    final view = tester.widget<DeviceStreamView>(find.byType(DeviceStreamView));
    expect(view.hasControl, isTrue);
    expect(find.bySemanticsLabel('Back'), findsOneWidget);
    expect(
      tester.getBottomLeft(find.byType(StreamStatusPill)).dy,
      lessThan(tester.getBottomLeft(find.byType(DeviceStreamView)).dy),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 400,
          height: 500,
          child: DeviceStream(
            session: h.session,
            navigationBuilder: (_, _) => const SizedBox.shrink(),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(StreamNavigationBar), findsNothing);
  });

  testWidgets('a dropped open session shows the disconnected label', (
    tester,
  ) async {
    final h = Harness();
    await tester.runAsync(h.connect);
    await mount(
      tester,
      h,
      labels: const StreamLabels(
        disconnected: 'Lost the phone',
        reconnecting: 'Trying again',
      ),
    );
    expect(find.text('Lost the phone'), findsNothing);
    await tester.runAsync(() async {
      h.ws.serverClose();
      await pump();
    });
    await tester.pump();
    expect(find.text('Lost the phone'), findsOneWidget);
    expect(find.text('Trying again'), findsNothing);
    // A refused reconnect is not a dropped session: the generic label returns.
    h.connector.failWith = StateError('offline');
    await tester.runAsync(() => h.advance(1000));
    await tester.pump();
    expect(find.text('Lost the phone'), findsNothing);
    expect(find.text('reconnecting (2/6)'), findsOneWidget);
  });

  testWidgets('showNavigation false omits the bar', (tester) async {
    final h = Harness();
    await mountState(tester, h, initial: null, showNavigation: false);
    expect(find.byType(StreamNavigationBar), findsNothing);
    expect(find.bySemanticsLabel('Back'), findsNothing);
  });

  testWidgets('stopped shows Play and pill, no video, navigation or input', (
    tester,
  ) async {
    final h = Harness();
    await tester.runAsync(h.connect);
    await mountState(tester, h, onResume: () async {});
    expect(find.bySemanticsLabel('Resume device'), findsOneWidget);
    expect(find.text('Device stopped'), findsOneWidget);
    expect(find.byType(DeviceStreamView), findsNothing);
    expect(find.byType(StreamNavigationBar), findsNothing);
    expect(find.byType(StreamStatusPill), findsNothing);
    expect(h.session.closed.value, isFalse);
  });

  testWidgets('Play calls onResume once and shows Starting', (tester) async {
    final h = Harness();
    final pending = Completer<void>();
    var calls = 0;
    await mountState(
      tester,
      h,
      onResume: () {
        calls++;
        return pending.future;
      },
    );
    await tester.tap(find.bySemanticsLabel('Resume device'));
    await tester.pump();
    expect(calls, 1);
    expect(find.bySemanticsLabel('Resume device'), findsNothing);
    expect(find.text('Starting'), findsOneWidget);
    expect(find.text('Device stopped'), findsNothing);
    pending.complete();
    await tester.pump();
    await tester.pump();
    expect(calls, 1);
    expect(find.bySemanticsLabel('Resume device'), findsOneWidget);
    expect(find.text('Device stopped'), findsOneWidget);
    expect(find.text('Starting'), findsNothing);
  });

  testWidgets('a settle for an earlier target is ignored', (tester) async {
    final h = Harness();
    final other = Harness();
    final pending = Completer<void>();
    final session = ValueNotifier(h.session);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await closeSession(tester, h.session);
      await closeSession(tester, other.session);
      session.dispose();
    });
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 400,
          height: 500,
          child: ValueListenableBuilder<DeviceStreamSession>(
            valueListenable: session,
            builder: (_, value, _) => DeviceStream(
              session: value,
              deviceState: 'stopped',
              onResume: () {
                calls++;
                return value == h.session
                    ? pending.future
                    : Completer<void>().future;
              },
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.bySemanticsLabel('Resume device'));
    await tester.pump();
    session.value = other.session;
    await tester.pump();
    // The new target starts at Play, and the old resume settling changes nothing.
    expect(find.bySemanticsLabel('Resume device'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Resume device'));
    await tester.pump();
    expect(find.text('Starting'), findsOneWidget);
    pending.complete();
    await tester.pump();
    await tester.pump();
    expect(calls, 2);
    expect(find.text('Starting'), findsOneWidget);
    expect(find.bySemanticsLabel('Resume device'), findsNothing);
  });

  testWidgets('a failing onResume brings Play back and can run again', (
    tester,
  ) async {
    final h = Harness();
    var calls = 0;
    await mountState(
      tester,
      h,
      onResume: () async {
        calls++;
        throw StateError('refused');
      },
    );
    await tester.tap(find.bySemanticsLabel('Resume device'));
    await tester.pump();
    await tester.pump();
    expect(find.bySemanticsLabel('Resume device'), findsOneWidget);
    expect(find.text('Device stopped'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Resume device'));
    await tester.pump();
    await tester.pump();
    expect(calls, 2);
  });

  testWidgets('a late failure after the stopped view is gone is ignored', (
    tester,
  ) async {
    final h = Harness();
    final pending = Completer<void>();
    final state = await mountState(tester, h, onResume: () => pending.future);
    await tester.tap(find.bySemanticsLabel('Resume device'));
    await tester.pump();
    state.value = 'ready';
    await tester.pump();
    expect(find.text('Starting'), findsNothing);
    pending.completeError(StateError('late'));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('leaving stopped shows the stream again', (tester) async {
    final h = Harness();
    final state = await mountState(tester, h, onResume: () async {});
    expect(find.byType(DeviceStreamView), findsNothing);
    state.value = 'ready';
    await tester.pump();
    expect(find.byType(DeviceStreamView), findsOneWidget);
    expect(find.text('Device stopped'), findsNothing);
    expect(find.bySemanticsLabel('Back'), findsOneWidget);
  });

  testWidgets(
    'showResumeButton false and missing onResume show the pill only',
    (tester) async {
      final h = Harness();
      await mountState(
        tester,
        h,
        onResume: () async {},
        showResumeButton: false,
      );
      expect(find.text('Device stopped'), findsOneWidget);
      expect(find.bySemanticsLabel('Resume device'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      final g = Harness();
      await mountState(tester, g);
      expect(find.text('Device stopped'), findsOneWidget);
      expect(find.bySemanticsLabel('Resume device'), findsNothing);
    },
  );

  testWidgets('stopped labels are overridable', (tester) async {
    final h = Harness();
    final pending = Completer<void>();
    await mountState(
      tester,
      h,
      onResume: () => pending.future,
      labels: const StreamLabels(
        resume: 'Fortsetzen',
        stopped: 'Gestoppt',
        starting: 'Startet',
      ),
    );
    expect(find.text('Gestoppt'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Fortsetzen'));
    await tester.pump();
    expect(find.text('Startet'), findsOneWidget);
  });

  testWidgets('connected keeps video, navigation sends exact DOWN/UP pairs', (
    tester,
  ) async {
    final h = Harness();
    await tester.runAsync(h.connect);
    await tester.runAsync(() async {
      h.peer.emitVideo(_Video());
      await pump();
    });
    await mount(tester, h);
    expect(find.byType(RTCVideoView), findsOneWidget);
    expect(find.byType(StreamStatusPill), findsNothing);
    h.peer.controlChannel.sent.clear();
    for (final label in ['Back', 'Home', 'Recent']) {
      await tester.tap(find.bySemanticsLabel(label));
    }
    expect(h.peer.controlChannel.sent, [
      for (final code in [4, 3, 187]) ...[
        encodeKeycode(action: 0, keycode: code),
        encodeKeycode(action: 1, keycode: code),
      ],
    ]);
  });

  // ---- phone box and channel gate -----------------------------------------

  Future<void> mountSized(
    WidgetTester tester,
    Harness h, {
    required double width,
    required double height,
    StreamNavigationBuilder navigation = defaultStreamNavigation,
  }) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: width,
            height: height,
            child: DeviceStream(
              session: h.session,
              navigationBuilder: navigation,
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(pump);
    await tester.pump();
  }

  Future<void> connectWithFrame(
    WidgetTester tester,
    Harness h,
    int width,
    int height,
  ) async {
    await tester.runAsync(h.connect);
    await tester.runAsync(() async {
      h.peer.stats = VideoStats(width: width, height: height, framesDecoded: 1);
      h.peer.emitVideo(_Video());
      await pump();
    });
  }

  Future<void> disposeSessions(
    WidgetTester tester,
    List<Harness> sessions,
  ) async {
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      for (final h in sessions) {
        await closeSession(tester, h.session);
      }
    });
  }

  testWidgets(
    'a 360x800 frame in a wide container is a phone box with the row',
    (tester) async {
      final h = Harness();
      await disposeSessions(tester, [h]);
      await connectWithFrame(tester, h, 360, 800);
      await mountSized(tester, h, width: 1000, height: 856);
      final video = find.byType(DeviceStreamView);
      final bar = find.byType(StreamNavigationBar);
      expect(
        tester.getSize(video).width / tester.getSize(video).height,
        closeTo(.45, .001),
      );
      expect(tester.getSize(video).height, closeTo(800, 1));
      expect(
        tester.getSize(bar).width,
        closeTo(tester.getSize(video).width, .01),
      );
      expect(
        tester.getTopLeft(bar).dy,
        closeTo(tester.getBottomLeft(video).dy, .01),
      );
      expect(
        tester.getTopLeft(bar).dx,
        closeTo(tester.getTopLeft(video).dx, .01),
      );
      expect(tester.getCenter(video).dx, closeTo(600, .01));
    },
  );

  testWidgets('a 16:9 frame is width limited and the row sits under it', (
    tester,
  ) async {
    final h = Harness();
    await disposeSessions(tester, [h]);
    await connectWithFrame(tester, h, 1920, 1080);
    await mountSized(tester, h, width: 1000, height: 800);
    final video = find.byType(DeviceStreamView);
    final bar = find.byType(StreamNavigationBar);
    expect(tester.getSize(video).width, closeTo(1000, 1));
    expect(tester.getSize(video).height, closeTo(562.5, 1));
    expect(
      tester.getTopLeft(bar).dy,
      closeTo(tester.getBottomLeft(video).dy, .01),
    );
    expect(tester.getSize(bar).width, closeTo(1000, 1));
  });

  testWidgets('the height budget is the navigation slot, empty means none', (
    tester,
  ) async {
    final h = Harness();
    await disposeSessions(tester, [h]);
    await connectWithFrame(tester, h, 360, 800);
    await mountSized(
      tester,
      h,
      width: 1000,
      height: 800,
      navigation: (_, _) => const SizedBox(height: 100, child: Text('tall')),
    );
    final video = find.byType(DeviceStreamView);
    expect(tester.getSize(video).height, closeTo(700, 1));
    expect(tester.getSize(find.text('tall')).height, closeTo(100, .01));
    await mountSized(
      tester,
      h,
      width: 1000,
      height: 800,
      navigation: (_, _) => const SizedBox.shrink(),
    );
    expect(
      tester.getSize(find.byType(DeviceStreamView)).height,
      closeTo(800, 1),
    );
  });

  testWidgets('a new target without a frame size is 9/20 until known', (
    tester,
  ) async {
    final h = Harness();
    final next = Harness();
    await disposeSessions(tester, [h, next]);
    await connectWithFrame(tester, h, 1920, 1080);
    await mountSized(tester, h, width: 1000, height: 856);
    expect(
      tester.getSize(find.byType(DeviceStreamView)).width,
      closeTo(1000, 1),
    );
    await tester.runAsync(next.connect);
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 1000,
            height: 856,
            child: DeviceStream(session: next.session),
          ),
        ),
      ),
    );
    await tester.runAsync(pump);
    await tester.pump();
    final size = tester.getSize(find.byType(DeviceStreamView));
    expect(size.width / size.height, closeTo(9 / 20, .001));
  });

  testWidgets('navigation follows the control channel, late events do not', (
    tester,
  ) async {
    final h = Harness();
    await disposeSessions(tester, [h]);
    await tester.runAsync(h.connect);
    await mount(tester, h);
    bool enabled() => tester
        .widget<StreamNavigationBar>(find.byType(StreamNavigationBar))
        .state
        .canControl;
    expect(enabled(), isTrue);
    final first = h.peer;
    first.controlChannel.setState(ChannelState.closed);
    await tester.pump();
    expect(enabled(), isFalse);
    first.controlChannel.setState(ChannelState.open);
    await tester.pump();
    expect(enabled(), isTrue);
    // A new attempt retires the first peer; its late open must not count.
    // Teardown of the first peer is still running when its late event arrives.
    final gate = first.closeGate = Completer<void>();
    h.connector.failWith = StateError('offline');
    h.ws.serverClose();
    await tester.runAsync(pump);
    await tester.pump();
    expect(enabled(), isFalse);
    first.controlChannel.setState(ChannelState.open);
    await tester.pump();
    expect(enabled(), isFalse);
    gate.complete();
    await tester.runAsync(pump);
  });

  testWidgets('navigation is off while the stream is not live', (tester) async {
    final h = Harness();
    await disposeSessions(tester, [h]);
    await tester.runAsync(h.connect);
    await mount(tester, h);
    bool enabled() => tester
        .widget<StreamNavigationBar>(find.byType(StreamNavigationBar))
        .state
        .canControl;
    expect(enabled(), isTrue);
    // The channel stays open while the peer drops and the session waits to reconnect.
    h.peer.emitState(PeerState.disconnected);
    await tester.runAsync(pump);
    await tester.pump();
    expect(h.session.controlOpen.value, isTrue);
    expect(h.session.status.value, isNot(isA<StreamConnected>()));
    expect(enabled(), isFalse);
    h.peer.emitState(PeerState.connected);
    await tester.runAsync(pump);
    await tester.pump();
    expect(h.session.status.value, isA<StreamConnected>());
    expect(enabled(), isTrue);
  });

  testWidgets('a row taller at the fitted width keeps video and row inside', (
    tester,
  ) async {
    final h = Harness();
    await disposeSessions(tester, [h]);
    await connectWithFrame(tester, h, 360, 800);
    await mountSized(
      tester,
      h,
      width: 1000,
      height: 800,
      navigation: (_, _) => LayoutBuilder(
        builder: (_, c) => SizedBox(height: c.maxWidth >= 500 ? 40 : 140),
      ),
    );
    final stage = tester.getRect(find.byType(DeviceStream));
    final video = tester.getRect(find.byType(DeviceStreamView));
    final row = tester.getRect(find.byType(LayoutBuilder).last);
    expect(row.height, closeTo(140, .01));
    expect(row.top, closeTo(video.bottom, .01));
    expect(row.width, closeTo(video.width, .01));
    expect(video.top, greaterThanOrEqualTo(stage.top - .01));
    expect(row.bottom, lessThanOrEqualTo(stage.bottom + .01));
    expect(video.width / video.height, closeTo(.45, .001));
  });

  testWidgets('the default row fits a narrow fitted width and stays tappable', (
    tester,
  ) async {
    final h = Harness();
    await disposeSessions(tester, [h]);
    await connectWithFrame(tester, h, 360, 800);
    await mountSized(tester, h, width: 1000, height: 240);
    expect(tester.takeException(), isNull);
    final row = tester.getRect(find.byType(StreamNavigationBar));
    final video = tester.getRect(find.byType(DeviceStreamView));
    expect(row.width, closeTo(video.width, .01));
    expect(
      row.bottom,
      lessThanOrEqualTo(tester.getRect(find.byType(DeviceStream)).bottom + .01),
    );
    h.peer.controlChannel.sent.clear();
    for (final label in ['Back', 'Home', 'Recent']) {
      final box = tester.getRect(find.bySemanticsLabel(label));
      expect(row.contains(box.center), isTrue);
      expect(
        row.left <= box.left + .01 && box.right <= row.right + .01,
        isTrue,
      );
      await tester.tapAt(box.center);
    }
    expect(h.peer.controlChannel.sent, hasLength(6));
  });

  testWidgets('the stopped pill takes the theme typography', (tester) async {
    final h = Harness();
    await tester.pumpWidget(
      MaterialApp(
        home: StreamTheme(
          tokens: const StreamTokens(
            typography: TextStyle(fontSize: 14, fontFamily: 'ThemeFont'),
          ),
          child: SizedBox(
            width: 400,
            height: 500,
            child: DeviceStream(session: h.session, deviceState: 'stopped'),
          ),
        ),
      ),
    );
    final text = tester.widget<Text>(find.text('Device stopped'));
    expect(text.style!.fontFamily, 'ThemeFont');
    await tester.pumpWidget(const SizedBox());
    await closeSession(tester, h.session);
  });

  testWidgets('a late open after close leaves navigation disabled', (
    tester,
  ) async {
    final h = Harness();
    await tester.runAsync(h.connect);
    await mount(tester, h);
    bool enabled() => tester
        .widget<StreamNavigationBar>(find.byType(StreamNavigationBar))
        .state
        .canControl;
    expect(enabled(), isTrue);
    final peer = h.peer;
    unawaited(h.session.close());
    peer.controlChannel.setState(ChannelState.open);
    await tester.pump();
    expect(enabled(), isFalse);
    expect(h.session.controlOpen.value, isFalse);
    await tester.runAsync(pump);
  });

  testWidgets(
    'display-only keeps video and blocks view, navigation and controller input',
    (tester) async {
      final h = Harness();
      await tester.runAsync(h.connect);
      await tester.runAsync(() async {
        h.peer.emitVideo(_Video());
        await pump();
      });
      await mount(tester, h, hasControl: false);
      expect(find.byType(RTCVideoView), findsOneWidget);
      expect(
        tester
            .widget<DeviceStreamView>(find.byType(DeviceStreamView))
            .hasControl,
        isFalse,
      );
      expect(
        tester
            .widget<StreamNavigationBar>(find.byType(StreamNavigationBar))
            .state
            .canControl,
        isFalse,
      );
      h.peer.controlChannel.sent.clear();
      tester
          .widget<DeviceStreamView>(find.byType(DeviceStreamView))
          .controller!
          .sendSystemKey(SystemKey.back);
      await tester.tap(find.bySemanticsLabel('Home'));
      await tester.tap(find.byType(DeviceStreamView));
      expect(h.peer.controlChannel.sent, isEmpty);
    },
  );

  testWidgets('reconnect attempts, unavailable and retry share control rule', (
    tester,
  ) async {
    final h = Harness(
      credentials: (_) => const StreamCredentials(
        url: 'wss://stream.example.test/s',
        token: 'stable',
      ),
    );
    h.connector.failWith = StateError('offline');
    await mount(tester, h);
    await tester.runAsync(() async {
      h.session.start();
      await pump();
    });
    await tester.pump();
    expect(find.text('reconnecting'), findsOneWidget);
    await tester.runAsync(() => h.advance(1000));
    await tester.pump();
    expect(find.text('reconnecting (2/6)'), findsOneWidget);
    await exhaust(tester, h);
    expect(find.text('device stream unavailable'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(
      tester.widget<DeviceStreamView>(find.byType(DeviceStreamView)).hasControl,
      isFalse,
    );
    expect(
      tester
          .widget<StreamNavigationBar>(find.byType(StreamNavigationBar))
          .state
          .canControl,
      isFalse,
    );
    final before = h.connector.uris.length;
    await tester.tap(find.text('Retry'));
    await tester.runAsync(pump);
    await tester.pump();
    expect(h.connector.uris.length, before + 1);
    expect(find.text('Retry'), findsNothing);
    expect(
      tester.widget<DeviceStreamView>(find.byType(DeviceStreamView)).hasControl,
      isTrue,
    );
  });

  testWidgets(
    'custom slots receive scoped container, state and working retry',
    (tester) async {
      final h = Harness();
      StreamOverlayState? overlay;
      StreamNavigationState? nav;
      await mount(
        tester,
        h,
        placeholder: (context, state) {
          overlay = state;
          return const Center(child: Text('custom placeholder'));
        },
        unavailable: (context, state) {
          overlay = state;
          return Center(
            child: TextButton(
              onPressed: state.retry,
              child: const Text('custom retry'),
            ),
          );
        },
        navigation: (context, state) {
          nav = state;
          return const SizedBox(height: 40, child: Text('custom navigation'));
        },
      );
      expect(find.text('custom placeholder'), findsOneWidget);
      expect(overlay!.labels, const StreamLabels());
      expect(overlay!.status, const StreamConnecting());
      expect(nav!.canControl, isFalse);
      await exhaust(tester, h);
      expect(find.text('custom retry'), findsOneWidget);
      expect(nav!.canControl, isFalse);
      await tester.tap(find.text('custom retry'));
      await tester.runAsync(pump);
      await tester.pump();
      expect(find.text('custom retry'), findsNothing);
      expect(nav!.canControl, isFalse);
    },
  );

  testWidgets(
    'composite owns wake adapter and detaches on session replacement',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final old = Harness();
      old.connector.failWith = StateError('offline');
      final next = Harness();
      next.connector.failWith = StateError('offline');
      final online = StreamController<bool>.broadcast(sync: true);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        await closeSession(tester, old.session);
        await closeSession(tester, next.session);
        await online.close();
      });
      await tester.runAsync(() async {
        old.session.start();
        next.session.start();
        await pump();
      });
      Widget view(Harness h) => MaterialApp(
        home: SizedBox(
          width: 400,
          height: 500,
          child: DeviceStream(session: h.session, connectivity: online.stream),
        ),
      );
      await tester.pumpWidget(view(old));
      await tester.pump();
      final oldBefore = old.connector.uris.length;
      online.add(true);
      await tester.runAsync(pump);
      await tester.pump();
      expect(old.connector.uris.length, oldBefore);
      online.add(false);
      online.add(true);
      await tester.runAsync(pump);
      await tester.pump();
      expect(old.connector.uris.length, oldBefore + 1);
      await tester.pumpWidget(view(next));
      await tester.pump();
      final nextBefore = next.connector.uris.length;
      online.add(true);
      await tester.runAsync(pump);
      expect(next.connector.uris.length, nextBefore);
      online.add(false);
      online.add(true);
      await tester.runAsync(pump);
      await tester.pump();
      expect(next.connector.uris.length, nextBefore + 1);
      expect(old.connector.uris.length, oldBefore + 1);
      await tester.pumpWidget(const SizedBox());
      online.add(false);
      online.add(true);
      await tester.runAsync(pump);
      expect(next.connector.uris.length, nextBefore + 1);
    },
  );

  testWidgets(
    'real composite renderer survives approval tabs and responsive resize',
    (tester) async {
      final h = Harness();
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        await closeSession(tester, h.session);
      });
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(375, 900);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final card = TaskApprovalCard(
        approval: const PendingApproval(
          approvalId: 'a',
          kind: 'unknown',
          expiresAt: 'invalid',
        ),
        onDecide: (_) {},
        device: DeviceStream(session: h.session),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: card)),
        ),
      );
      await tester.pump();
      await tester.runAsync(pump);
      await tester.pump();
      expect(rendererCreates, 1);
      await tester.tap(find.text('Device'));
      await tester.pump();
      expect(find.byType(StreamNavigationBar), findsOneWidget);
      tester.view.physicalSize = const Size(1280, 900);
      await tester.pump();
      expect(rendererCreates, 1);
      expect(find.byType(DeviceStream), findsOneWidget);
      tester.view.physicalSize = const Size(375, 900);
      await tester.pump();
      await tester.tap(find.text('Details'));
      await tester.pump();
      expect(rendererCreates, 1);
      expect(find.byType(DeviceStream, skipOffstage: false), findsOneWidget);
    },
  );
}
