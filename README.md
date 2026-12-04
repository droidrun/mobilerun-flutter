<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/mobilerun-dark.png" />
    <source media="(prefers-color-scheme: light)" srcset="assets/mobilerun.png" />
    <img src="assets/mobilerun.png" alt="Mobilerun" height="44" />
  </picture>
</p>

<h1 align="center">mobilerun-flutter</h1>

<p align="center">
  <strong>Embed Mobilerun device streaming and remote input in your Flutter app.</strong><br />
  Live WebRTC video, touch and keyboard control, task approvals and optional UI for Android and iOS.
</p>

<div align="center">

<a href="https://docs.mobilerun.ai/partners">🤝 Partner guide</a>
·
<a href="https://docs.mobilerun.ai">📕 Documentation</a>
·
<a href="https://cloud.mobilerun.ai">☁️ Mobilerun Cloud</a>

![Version](https://img.shields.io/badge/version-0.1.0-blue.svg)
![Platforms](https://img.shields.io/badge/Android-24%2B%20%7C%20iOS%2013%2B-blue.svg)
[![License](https://img.shields.io/badge/license-Apache--2.0-blue.svg)](./LICENSE)
[![Discord](https://img.shields.io/discord/1360219330318696488?color=white&label=Discord&logo=discord&logoColor=white)](https://discord.gg/ZZbKEZZkwK)

[React](https://github.com/droidrun/mobilerun-react) · [Android](https://github.com/droidrun/mobilerun-android) · [iOS](https://github.com/droidrun/mobilerun-swift) · **Flutter**

</div>

## Install

Add the package from [pub.dev](https://pub.dev/packages/mobilerun_flutter):

```sh
flutter pub add mobilerun_flutter
```

Or add it to your app's `pubspec.yaml` by hand:

```yaml
dependencies:
  flutter:
    sdk: flutter
  mobilerun_flutter: ^0.1.0
```

Run `flutter pub get`, then import `package:mobilerun_flutter/mobilerun_flutter.dart`.

The host Android app needs `<uses-permission android:name="android.permission.INTERNET" />`
in `android/app/src/main/AndroidManifest.xml`, including release builds. Set
`uses-material-design: true` under `flutter:` in the host's `pubspec.yaml` for the default UI icons.

> **Building Mobilerun phones into your platform?** Start with the [Partner guide](https://docs.mobilerun.ai/partners). It walks through the API key, one phone per user, stream tokens and live viewing step by step.

<table>
<tr>
<td width="280" valign="top">
<img src="assets/preview.png" alt="Flutter sample with live device video and remote controls" width="260" />
</td>
<td valign="top">
<strong>In this package</strong>
<ul>
<li><code>DeviceStreamSession</code> — connection, recovery and screenshots.</li>
<li><code>DeviceStream</code> — video with status overlays and navigation; pass <code>deviceState</code>, <code>onResume</code>, <code>showNavigation</code> and <code>showResumeButton</code> for stopped devices.</li>
<li><code>DeviceStreamView</code> — video and input for your own UI.</li>
<li><code>DeviceStreamController</code> — keyboard and system-key controls.</li>
<li><code>StreamCredentials</code> — stream target and token provider.</li>
<li><code>StreamLifecycle</code> — app visibility and network recovery.</li>
<li><code>TaskApprovalController</code> — approval fetching and decisions.</li>
<li><code>TaskApprovalCard</code> — approval details and action buttons.</li>
<li><code>StreamTheme</code> and labels — styling and localization.</li>
<li><code>StreamStats</code> — connection and video statistics.</li>
</ul>
<strong>Requirements</strong>
<ul>
<li>Android API 24+ or iOS 13+; the example targets iOS 15+.</li>
<li>Flutter 3.47.9+ with Dart 3.13.7+.</li>
<li>A Mobilerun API key on your server.</li>
</ul>
</td>
</tr>
</table>

## Quick start

1. Your server mints a short-lived stream token for one device with your API key
   with `client.streamTokens.create(...)`. Follow the [Partner guide](https://docs.mobilerun.ai/partners).
2. Your app's `tokenProvider` asks your server for a stream token before each connection.
3. The SDK opens the stream with that stream token, one token per connection, and reconnects with a fresh one.

On your Node server, install `@mobilerun/sdk@6.3.0` and mint with
`MOBILERUN_API_KEY` from the server environment (never ship it in the app).
Authenticate your user and check they own the device first:

```js
import { MobilerunSDK } from '@mobilerun/sdk';

const client = new MobilerunSDK({
  apiKey: process.env.MOBILERUN_API_KEY,
});

// Authenticate your user and authorize this device before calling.
async function mintStreamToken(authorizedDeviceId, allowedOrigins) {
  const { key, keyId, expiresAt } = await client.streamTokens.create({
    deviceId: authorizedDeviceId,
    ttlSeconds: 120,
    allowedOrigins, // Optional server-owned policy for browser embeds.
  }, { maxRetries: 0 });
  // Keep keyId/expiry on the server if needed; return only the fresh key.
  return key;
}
```

The SDK returns `{key, keyId, expiresAt}`. Omit `allowedOrigins` for native-only
apps; set it to your permitted site origins for browser embeds.
REST fallback: `POST https://api.mobilerun.ai/v1/identity/stream-keys` with the same request fields.

In your app, using your backend client and the device's stream URL:
The default connectivity seed is asynchronous. Attach the lifecycle before `start()`;
to guarantee no provider call on a launch known to be offline, seed availability from
your own snapshot before starting. This example uses `connectivity_plus` for that
snapshot: declare it in the host app and import `package:connectivity_plus/connectivity_plus.dart`.

```dart
final session = DeviceStreamSession(
  credentials: () async => StreamCredentials(
    url: streamUrl,
    // Called before every connection, including each reconnect.
    tokenProvider: () => backend.mintStreamToken(deviceId),
  ),
  onError: (error) =>
      debugPrint('stream ${error.reason.code} attempt ${error.attempt}'),
);
final routes = await Connectivity().checkConnectivity();
session.setNetworkAvailable(routes.any((route) => route != ConnectivityResult.none));
final lifecycle = StreamLifecycle(session: session);
session.start();
// Inside a bounded area, such as Expanded:
DeviceStream(
  session: session,
  observeLifecycle: false, // The adapter above owns observation.
  labels: const StreamLabels(unavailable: 'Phone offline', retry: 'Try again'),
);
// When finished: lifecycle.dispose(); await session.close();
```

`onError` reasons are `credentials_unavailable`, `connection_refused`,
`token_rejected` (HTTP 401 on connect), `disconnected` and `unknown`;
`isFinal` is true when the SDK stopped retrying, including a failed attempt waiting offline.

**Credential modes.** `tokenProvider` is the recommended path: one fresh stream token per
connection. The static `StreamCredentials.token` is deprecated and kept for runtime-file compatibility.
It is an explicit exception: a reconnect **reuses the same static token**
(the SDK logs one deprecation warning per session). That works for a long-lived
token, but a single-use stream token is rejected on the second connect, so single-use
stream tokens need `tokenProvider`.

## Microphone and camera publish

Supply `StreamConfig(publishCapabilities: ...)` from your backend's per-device
capabilities response before connecting. `DeviceStream` then shows a floating
microphone/camera pill over the video; hide it with `showPublishControls: false`.
The snapshot describes device support; the server still decides each request.

```dart
// After the viewer connects, from an explicit user action:
try {
  await session.startPublish(const PublishOptions(audio: true, video: true));
} on PublishException catch (error) {
  debugPrint(error.failure.reason.code);
}
// Observe session.publishState (ValueListenable<PublishState>).
await session.stopPublish(); // Viewing and output mute are independent.
```

Inputs open only after server acceptance; refused or silent requests never prompt.
Audio is required. Stop before changing input kinds; reconnect never resumes
capture. Publish errors use the existing `onError` with `operation == 'publish'`.
See [publish setup and lifecycle](doc/publish.md) for permissions, labels,
capability delivery, supported codecs and failure details.

## Guides

Coding agents: use the [device stream integration skill](skills/mobilerun-device-stream/SKILL.md).

| Guide | Covers |
| --- | --- |
| [Stream tokens](doc/stream-tokens.md) | Single-use stream tokens, deadlines, retries, `onError` reasons and static-token compatibility. |
| [Video and input](doc/video-and-input.md) | Touch, keyboard, host back, URLs and screenshots. |
| [Default UI](doc/default-ui.md) | Navigation, overlays, custom builders, themes and labels. |
| [Task approvals](doc/task-approvals.md) | Backend callbacks, polling, decisions and card customization. |
| [Session and lifecycle](doc/lifecycle.md) | Status, codecs, credentials, visibility and network recovery. |
| [Statistics](doc/stats.md) | Stats fields, sampling and the benchmark procedure. |

## Contributing

<a id="development"></a>

See [CONTRIBUTING.md](CONTRIBUTING.md) for building, tests, conformance fixtures, the example app and releases.
Report vulnerabilities privately through [SECURITY.md](SECURITY.md).

## License

[Apache-2.0](LICENSE). See [third-party notices](THIRD_PARTY_NOTICES.md) for
`flutter_webrtc` and its native WebRTC dependencies, including app redistribution requirements.
