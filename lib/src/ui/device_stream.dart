// Copyright 2026 Mobilerun
// SPDX-License-Identifier: Apache-2.0

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../core/device_stream_session.dart';
import '../core/reconnect_policy.dart';
import '../core/stream_error.dart';
import '../core/input/input_geometry.dart';
import '../core/stream_status.dart';
import '../widgets/device_stream_view.dart';
import 'device_stopped.dart';
import 'stream_button.dart';
import 'stream_publish_pill.dart';
import 'stream_labels.dart';
import 'stream_lifecycle.dart';
import 'stream_status_pill.dart';
import 'stream_theme.dart';

/// State passed to overlay slots inside the bounded stream container.
final class StreamOverlayState {
  /// Creates an overlay state.
  const StreamOverlayState({
    this.status = const StreamConnecting(),
    this.labels = const StreamLabels(),
    this.error,
    required this.retry,
  });

  /// Current session state.
  final StreamStatus status;

  /// Localized strings.
  final StreamLabels labels;

  /// The latest failed attempt, or null while none failed in this cycle.
  final StreamError? error;

  /// Retry a session which exhausted its attempts.
  final VoidCallback retry;
}

String _overlayLabel(StreamOverlayState state) => switch (state.status) {
  StreamReconnecting()
      when state.error?.reason == StreamErrorReason.disconnected =>
    state.labels.disconnected,
  StreamReconnecting(:final attempt) when attempt > 1 =>
    state.labels.reconnectingAttempt
        .replaceAll('{attempt}', '$attempt')
        .replaceAll('{max}', '${ReconnectPolicy.maxAttempts}'),
  StreamReconnecting() => state.labels.reconnecting,
  _ => state.labels.connecting,
};

/// A replacement overlay slot.
typedef StreamOverlayBuilder = Widget Function(
  BuildContext context,
  StreamOverlayState state,
);

/// One navigation state object shared by the default and custom bar.
final class StreamNavigationState {
  /// Creates navigation state.
  const StreamNavigationState({
    this.canControl = true,
    this.labels = const StreamLabels(),
    required this.onAction,
  });

  /// Same local input switch used by the view.
  final bool canControl;

  /// Localized accessible button labels.
  final StreamLabels labels;

  /// Sends an explicit Back, Home or Recent action.
  final ValueChanged<SystemKey> onAction;
}

/// Builds navigation under the video.
typedef StreamNavigationBuilder = Widget Function(
  BuildContext context,
  StreamNavigationState state,
);

/// Default navigation slot.
Widget defaultStreamNavigation(
  BuildContext context,
  StreamNavigationState state,
) => StreamNavigationBar(state: state);

/// Default corner placeholder, positioned within the stream container.
Widget defaultStreamPlaceholder(
  BuildContext context,
  StreamOverlayState state,
) => Align(
  alignment: Alignment.bottomLeft,
  child: Padding(
    padding: const EdgeInsets.all(16),
    child: StreamStatusPill(label: _overlayLabel(state)),
  ),
);

/// Default unavailable message and retry action.
Widget defaultStreamUnavailable(
  BuildContext context,
  StreamOverlayState state,
) {
  final t = StreamTheme.of(context);
  return Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.wifi_off,
          size: 40,
          color: t.mutedForeground.withValues(alpha: .5),
        ),
        const SizedBox(height: 12),
        Text(
          state.labels.unavailable,
          style: t.typography.copyWith(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: t.mutedForeground,
          ),
        ),
        const SizedBox(height: 12),
        StreamButton(
          label: state.labels.retry,
          icon: Icons.refresh,
          outline: true,
          onPressed: state.retry,
        ),
      ],
    ),
  );
}

// Fixed like the Cloud phone screen: dark whatever StreamTheme says.
const _navBackground = Color(0xF2000000);
const _navButtonSize = 28.0;
// The default row's height: fixed, so it never depends on the fitted width.
const _navRowHeight = 56.0;
final _navButtonStyle = ButtonStyle(
  shape: const WidgetStatePropertyAll(CircleBorder()),
  foregroundColor: WidgetStateProperty.resolveWith(
    (states) => states.contains(WidgetState.disabled)
        ? const Color(0x4DFFFFFF)
        : const Color(0x8CFFFFFF),
  ),
  overlayColor: const WidgetStatePropertyAll(Color(0x1AFFFFFF)),
);

/// Native Back/Home/Recent bar. The device service decides actual permissions.
class StreamNavigationBar extends StatelessWidget {
  /// Creates the bar from a single state object.
  const StreamNavigationBar({super.key, required this.state});

  /// Navigation actions and current local input configuration.
  final StreamNavigationState state;
  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: _navBackground,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: SizedBox(
          height: _navRowHeight,
          child: Row(
            children: [
              for (final item in [
                (SystemKey.back, Icons.chevron_left, state.labels.back),
                (SystemKey.home, Icons.circle_outlined, state.labels.home),
                (SystemKey.recent, Icons.crop_square, state.labels.recent),
              ])
                // The buttons share the width and scale down instead of overflowing.
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: IconButton(
                      tooltip: item.$3,
                      icon: Icon(item.$2, semanticLabel: item.$3),
                      iconSize: 14,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints.tightFor(
                        width: _navButtonSize,
                        height: _navButtonSize,
                      ),
                      style: _navButtonStyle,
                      onPressed: state.canControl
                          ? () => state.onAction(item.$1)
                          : null,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Device video/input with replaceable white-label default chrome.
/// The embedding app owns session start and close.
class DeviceStream extends StatefulWidget {
  /// Creates a bounded stream composite. Every slot has explicit default content.
  const DeviceStream({
    super.key,
    required this.session,
    this.hasControl = true,
    this.showPublishControls = true,
    this.autofocus = false,
    this.labels = const StreamLabels(),
    this.controller,
    this.placeholderBuilder = defaultStreamPlaceholder,
    this.unavailableBuilder = defaultStreamUnavailable,
    this.navigationBuilder = defaultStreamNavigation,
    this.connectivity,
    this.observeLifecycle = true,
    this.deviceState,
    this.onResume,
    this.showNavigation = true,
    this.showResumeButton = true,
  });

  /// Session supplying video and state.
  final DeviceStreamSession session;

  /// Shows capability-backed microphone/camera controls over the video.
  final bool showPublishControls;

  /// Local input switch, never a backend permission decision.
  final bool hasControl;

  /// Requests hardware keyboard focus when mounted.
  final bool autofocus;

  /// Overrides built-in text.
  final StreamLabels labels;

  /// Optional keyboard/navigation handle.
  final DeviceStreamController? controller;

  /// Connecting/reconnecting overlay with container scope.
  final StreamOverlayBuilder placeholderBuilder;

  /// Unavailable overlay with retry and container scope.
  final StreamOverlayBuilder unavailableBuilder;

  /// Navigation slot receiving one state object.
  final StreamNavigationBuilder navigationBuilder;

  /// Replaces the default connectivity source and gates automatic attempts.
  final Stream<bool>? connectivity;

  /// Uses the lifecycle adapter by default; disable when the app already owns it.
  final bool observeLifecycle;

  /// Device state reported by the API. `'stopped'` shows a stopped screen instead of video.
  final String? deviceState;

  /// Called when the user taps Play on a stopped device; the host resumes the device.
  /// The pill reads "Starting" until this settles or [deviceState] changes;
  /// Play returns when it settles and the device is still stopped.
  final Future<void> Function()? onResume;

  /// Shows the Back/Home/Recent bar under the video.
  final bool showNavigation;

  /// Shows the Play button on a stopped device when [onResume] is given.
  final bool showResumeButton;
  @override
  State<DeviceStream> createState() => _DeviceStreamState();
}

class _DeviceStreamState extends State<DeviceStream> {
  final _controller = DeviceStreamController();
  StreamLifecycle? _lifecycle;
  @override
  void initState() {
    super.initState();
    _attach();
  }

  void _attach() {
    if (widget.observeLifecycle) {
      _lifecycle = StreamLifecycle(
        session: widget.session,
        connectivity: widget.connectivity,
      );
    }
  }

  @override
  void didUpdateWidget(DeviceStream oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session != widget.session ||
        oldWidget.observeLifecycle != widget.observeLifecycle) {
      _lifecycle?.dispose();
      _lifecycle = null;
      _attach();
    } else if (oldWidget.connectivity != widget.connectivity) {
      _lifecycle?.updateConnectivity(widget.connectivity);
    }
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = StreamTheme.of(context);
    final controller = widget.controller ?? _controller;
    return DefaultTextStyle(
      style: t.typography.copyWith(inherit: false, color: t.foreground),
      child: ListenableBuilder(
        listenable: Listenable.merge([
          widget.session.status,
          widget.session.closed,
          widget.session.lastError,
          widget.session.controlOpen,
          widget.session.videoSize,
        ]),
        builder: (context, _) {
          if (widget.deviceState == deviceStateStopped) {
            return DeviceStopped(
              key: ObjectKey(widget.session),
              deviceState: widget.deviceState,
              labels: widget.labels,
              onResume: widget.onResume,
              showResumeButton: widget.showResumeButton,
            );
          }
          final status = widget.session.status.value;
          final unavailable = status is StreamUnavailable;
          final canControl =
              widget.hasControl && !unavailable && !widget.session.closed.value;
          final navEnabled = _navEnabled(
            canControl: canControl,
            live: status is StreamConnected,
            controlOpen: widget.session.controlOpen.value,
          );
          final scope = StreamOverlayState(
            status: status,
            labels: widget.labels,
            error: widget.session.lastError.value,
            retry: widget.session.retry,
          );
          return ColoredBox(
            color: t.background,
            child: _StreamStage(
              fitted: status is StreamConnected,
              frame: widget.session.videoSize.value ?? _defaultFrame,
              video: Stack(
                fit: StackFit.expand,
                children: [
                  DeviceStreamView(
                    session: widget.session,
                    hasControl: canControl,
                    autofocus: widget.autofocus,
                    controller: controller,
                  ),
                  if (unavailable)
                    widget.unavailableBuilder(context, scope)
                  else if (status is! StreamConnected)
                    widget.placeholderBuilder(context, scope),
                  if (widget.showPublishControls &&
                      (widget.session.publishCapabilities?.supportsMicrophone ??
                          false))
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: StreamPublishPill(
                          session: widget.session,
                          labels: widget.labels,
                        ),
                      ),
                    ),
                ],
              ),
              navigation: widget.showNavigation
                  ? widget.navigationBuilder(
                      context,
                      StreamNavigationState(
                        canControl: navEnabled,
                        labels: widget.labels,
                        onAction: (key) {
                          if (navEnabled) controller.sendSystemKey(key);
                        },
                      ),
                    )
                  : null,
            ),
          );
        },
      ),
    );
  }
}

// Navigation needs local control, a live stream and an open control channel.
bool _navEnabled({
  required bool canControl,
  required bool live,
  required bool controlOpen,
}) => canControl && live && controlOpen;

// Shape of a phone until the first frame size is known.
const _defaultFrame = VideoSize(9, 20);

/// Video and navigation. While [fitted] the video area is exactly the frame
/// aspect-fitted into the width and the height left by the navigation row, and
/// the row sits directly under it at the same width, centered. Otherwise the
/// video fills the space above a full-width row.
class _StreamStage
    extends SlottedMultiChildRenderObjectWidget<_StageSlot, RenderBox> {
  const _StreamStage({
    required this.fitted,
    required this.frame,
    required this.video,
    required this.navigation,
  });

  final bool fitted;
  final VideoSize frame;
  final Widget video;
  final Widget? navigation;

  @override
  Iterable<_StageSlot> get slots => _StageSlot.values;

  @override
  Widget? childForSlot(_StageSlot slot) =>
      slot == _StageSlot.video ? video : navigation;

  @override
  _RenderStreamStage createRenderObject(BuildContext context) =>
      _RenderStreamStage(fitted, frame);

  @override
  void updateRenderObject(BuildContext context, _RenderStreamStage render) {
    render
      ..fitted = fitted
      ..frame = frame;
  }
}

enum _StageSlot { video, navigation }

class _RenderStreamStage extends RenderBox
    with SlottedContainerRenderObjectMixin<_StageSlot, RenderBox> {
  _RenderStreamStage(this._fitted, this._frame);

  bool _fitted;
  VideoSize _frame;

  set fitted(bool value) {
    if (value == _fitted) return;
    _fitted = value;
    markNeedsLayout();
  }

  set frame(VideoSize value) {
    if (value == _frame) return;
    _frame = value;
    markNeedsLayout();
  }

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void performLayout() {
    final video = childForSlot(_StageSlot.video)!;
    final navigation = childForSlot(_StageSlot.navigation);
    // The row's height can depend on its width: fit with the height measured at
    // full width, then once more with the height measured at the fitted width.
    var navHeight = _layoutNavigation(navigation, size.width);
    var videoSize = _videoSize(_below(navHeight));
    final fittedHeight = _layoutNavigation(navigation, videoSize.width);
    if (_fitted && fittedHeight != navHeight) {
      navHeight = fittedHeight;
      videoSize = _videoSize(_below(navHeight));
      navHeight = _layoutNavigation(navigation, videoSize.width);
    } else {
      navHeight = fittedHeight;
    }
    video.layout(BoxConstraints.tight(videoSize));
    final top = _fitted
        ? (size.height - videoSize.height - navHeight) / 2
        : 0.0;
    final left = (size.width - videoSize.width) / 2;
    (video.parentData! as BoxParentData).offset = Offset(left, top);
    (navigation?.parentData as BoxParentData?)?.offset = Offset(
      left,
      top + videoSize.height,
    );
  }

  Size _below(double navHeight) =>
      Size(size.width, math.max(0, size.height - navHeight));

  // Lays the row out at [width] (loose height) and returns its height.
  double _layoutNavigation(RenderBox? navigation, double width) {
    if (navigation == null) return 0;
    navigation.layout(
      BoxConstraints(minWidth: width, maxWidth: width),
      parentUsesSize: true,
    );
    return navigation.size.height;
  }

  Size _videoSize(Size available) {
    if (!_fitted) return available;
    return InputGeometry(
      available,
      _frame.width,
      _frame.height,
      rotation: _frame.rotation,
    ).rect.size;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    for (final child in children) {
      context.paintChild(
        child,
        (child.parentData! as BoxParentData).offset + offset,
      );
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (final child in children.toList().reversed) {
      final offset = (child.parentData! as BoxParentData).offset;
      final hit = result.addWithPaintOffset(
        offset: offset,
        position: position,
        hitTest: (result, transformed) =>
            child.hitTest(result, position: transformed),
      );
      if (hit) return true;
    }
    return false;
  }
}
