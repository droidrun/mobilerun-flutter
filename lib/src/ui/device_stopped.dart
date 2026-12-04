// Copyright 2026 Mobilerun
// SPDX-License-Identifier: Apache-2.0

import 'package:flutter/material.dart';

import 'stream_labels.dart';
import 'stream_theme.dart';

/// The API state value which shows the stopped screen.
const deviceStateStopped = 'stopped';

// Fixed like the navigation row: the stopped screen is black whatever StreamTheme says.
const _pillBackground = Color(0xCC000000);
const _pillBorder = Color(0x26FFFFFF);
const _pillContent = Color(0xB3FFFFFF);

/// Black screen with a status pill and, when allowed, a Play button.
class DeviceStopped extends StatefulWidget {
  /// Creates the stopped screen.
  const DeviceStopped({
    super.key,
    required this.deviceState,
    required this.labels,
    required this.onResume,
    required this.showResumeButton,
  });

  /// Current API state; a change ends the "Starting" phase, as does a settled resume.
  final String? deviceState;

  /// Localized strings.
  final StreamLabels labels;

  /// Host callback which resumes the device.
  final Future<void> Function()? onResume;

  /// Whether Play is offered.
  final bool showResumeButton;

  @override
  State<DeviceStopped> createState() => _DeviceStoppedState();
}

class _DeviceStoppedState extends State<DeviceStopped> {
  bool _resuming = false;

  @override
  void didUpdateWidget(DeviceStopped oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.deviceState != widget.deviceState) _resuming = false;
  }

  Future<void> _resume() async {
    final onResume = widget.onResume;
    if (onResume == null || _resuming) return;
    setState(() => _resuming = true);
    try {
      await onResume();
    } catch (_) {
      // A failed resume settles like a finished one: Play returns.
    }
    // The owner keys this view to its target: a settle for another one finds it unmounted.
    if (mounted) setState(() => _resuming = false);
  }

  @override
  Widget build(BuildContext context) {
    final labels = widget.labels;
    final canResume =
        widget.showResumeButton && widget.onResume != null && !_resuming;
    return ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Align(
            alignment: Alignment.bottomLeft,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: _pill(
                _resuming ? labels.starting : labels.stopped,
                _resuming ? const _Spinner() : const _PowerIcon(),
              ),
            ),
          ),
          if (canResume)
            Center(
              child: Semantics(
                button: true,
                label: labels.resume,
                excludeSemantics: true,
                onTap: _resume,
                child: GestureDetector(
                  onTap: _resume,
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: Color(0x66000000),
                          blurRadius: 8,
                          offset: Offset(0, 3),
                        ),
                      ],
                    ),
                    child: SizedBox(
                      width: 56,
                      height: 56,
                      child: Icon(
                        Icons.play_arrow,
                        size: 24,
                        color: Colors.black,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _pill(String label, Widget icon) => Semantics(
    liveRegion: true,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: _pillBackground,
        border: Border.all(color: _pillBorder),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            icon,
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                label,
                style: StreamTheme.of(context).typography.copyWith(
                  inherit: false,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: _pillContent,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _PowerIcon extends StatelessWidget {
  const _PowerIcon();

  @override
  Widget build(BuildContext context) =>
      const Icon(Icons.power_settings_new, size: 14, color: _pillContent);
}

class _Spinner extends StatelessWidget {
  const _Spinner();

  @override
  Widget build(BuildContext context) => const SizedBox(
    width: 14,
    height: 14,
    child: CircularProgressIndicator(strokeWidth: 2, color: _pillContent),
  );
}
