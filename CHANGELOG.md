## 0.2.0 (2026-12-04)

- `DeviceStream` now shows a dark Back / Home / Recent navigation row directly under the video, matching Mobilerun Cloud and the other native SDKs. The video is fitted to the device's aspect ratio and the row sits at the video's width in portrait and landscape; narrow widths shrink the keys instead of overflowing. A custom `navigationBuilder` row takes its own height. New `showNavigation` flag (default `true`) hides the row.
- Navigation keys are enabled only while the stream is connected, control is allowed and the control channel is open; events from an earlier connection can no longer re-enable them.
- Stopped devices: new `deviceState` and `onResume` parameters. With `deviceState: 'stopped'`, `DeviceStream` shows a "Device stopped" view with a Play button instead of video, sends no input and hides the navigation row. Tapping Play runs `onResume` and shows "Starting" until it completes. New `showResumeButton` flag (default `true`) keeps the stopped view and hides the button. The session stays owned by your app; restart streaming once the device leaves `stopped`.
- `StreamLabels` gains `resume`, `stopped` and `starting` labels.
- Docs: the README now lists the install step first and offers `flutter pub add mobilerun_flutter`.

All new parameters are named and optional, so existing code compiles unchanged. The default navigation row uses the new dark look.

## 0.1.0 (2026-11-24)

- Device streaming with WebRTC video, credential discovery and reconnection.
- Touch, mouse, hardware keyboard, IME and explicit system-key input.
- Default stream and approval UI with theme tokens and localized labels.
- Task approvals through authenticated backend callbacks.
- Read-only stream statistics and decoded video dimensions and rotation.
- App visibility and connectivity lifecycle integration.
- PNG screenshots with typed failure and timeout errors.
- `onError` failure reasons (`StreamError`); a fresh stream key per connect through `tokenProvider`; static `StreamCredentials.token` is deprecated but still reused on reconnect until the legacy token hard cut.
- Microphone and camera publish: startPublish / stopPublish with publish state and reasons, and a built-in control over the stream when the device supports it.
- Agent skill skills/mobilerun-device-stream for integrating the SDK.
