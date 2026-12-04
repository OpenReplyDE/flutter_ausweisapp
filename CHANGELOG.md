# Changes

Deutsche Fassung: [CHANGELOG.de.md](CHANGELOG.de.md)

## 0.4.0

A stop of the SDK that does not finish no longer blocks the eID without a hint, and only one `AusweisApp` uses the SDK at a time.

- New error code `restart_required`: if a stop of the SDK has not finished for 10 seconds, `start()` fails at once with `AusweisAppStartException` and `stop()` with `AusweisAppTransportException`, both with this code, instead of `timeout` after 15 seconds. The old SDK keeps running; ask the user to restart the app. If the stop finishes later, `start()` works again. `failureKind` stays `other`.
- A stop while another stop of the SDK is in progress now waits for that stop instead of queuing another one. Before, a stop or a start behind two slow stops could fail with `restart_required` although no stop hung.
- Changed behavior: when another `AusweisApp` calls `start()`, it takes the SDK over. The one that used it before receives `Disconnected`, also on iOS; its `isRunning` becomes `false`, its commands throw `AusweisAppNotRunningException`, and a `start()` of it still running fails with `start_failed`. Before, the older one kept `isRunning` and sent its commands into the newer one's session. An `AusweisApp` ended with `stop()` or `dispose()` receives no `Disconnected`. A flow the older one started keeps running in the SDK; call `cancel()` on it first if needed.
- README: the Android restart delay of the SDK service is corrected (1 second on a Pixel 5 at first), the known limitation on PIN, CAN and PUK names the Kotlin string on Android, and the section "SDK update" asks to compare the iOS C functions with the header.

## 0.3.3

The plugin is now also tested on a real Android device. The plugin's code is unchanged.

- `docs/device-test.md` records the results on a Pixel 5 with Android 14 and a real ID card. Reading the card, wrong PIN, CAN, cancellation, background, screen rotation, NFC switched off and a missing network are confirmed; a login against a production service is still open on Android.
- The integration guide gains the section "Behavior on Android to plan for": with NFC switched off, the SDK keeps waiting after `InsertCardRequested` and reports nothing, so ask `nfc.status()` yourself; when the ID card is missing as the PIN is sent, the SDK asks again with `InsertCardRequested`, and `Paused` did not occur.

## 0.3.2

GitHub recognises the license of the repository as EUPL 1.2 again. The plugin's code is unchanged.

- The notice at the top of `LICENSE` is a single line: "Copyright © 2026 Open Reply GmbH. Licensed under the EUPL 1.2. Source code:" and the address of the repository. With the four lines of 0.3.1, GitHub showed the license as "Other", because its detection removes only copyright lines and the title at the start of the file. An app's license list shows the same information as with 0.3.1, now on one line.

## 0.3.1

The file `LICENSE` now starts with the copyright notice. The plugin's code is unchanged.

- Above the license text, `LICENSE` names the plugin, the copyright holder Open Reply GmbH, the license (EUPL 1.2) and the address of the source code. An app's license list takes the file as it is from the build, so the plugin's entry now shows these lines. Flutter's own license page (`showLicensePage`) gets them with the next build; an app that keeps a list generated from the build in its repository has to generate it again.

## 0.3.0

Apps with iOS 16 as their minimum version can now include the plugin. The eID still works only from iOS 17, because the SDK needs it; on iOS 16, the plugin reports it as unavailable. On Android and on iOS 17 or newer, nothing changes for the app.

- The plugin's Swift package requires iOS 16.0 instead of 17.0.
- On iOS 16, `AusweisAppNfc.status()` returns `unsupported`, and `start()` fails with `AusweisAppStartException` (code `start_failed`, "The AusweisApp SDK needs iOS 17 or newer.").
- The SDK's binary uses functions of the system libraries that iOS 16 lacks, so an app that loads it at launch would not start on iOS 16. The app therefore no longer loads the SDK at launch: the framework stays embedded, and the plugin opens it at runtime with the first `start()` on iOS 17 or newer. For this, the Swift package adds the linker flag `-dead_strip_dylibs` to the app's linking; the README, section "iOS setup", describes what this means for other frameworks of the app.
- The example app's deployment target is 16.0.

Checked: an app with deployment target 16.0 builds and does not load `AusweisApp2.framework` at launch. On an iOS 26.5 simulator, the integration tests for the transport, the NFC state and an authentication with the simulator card pass with the SDK opened at runtime. Not yet checked: an iPhone with iOS 16 (Xcode 27.2 offers no iOS 16 simulator), an upload of an app with deployment target 16.0 to App Store Connect, and the changed loading of the SDK on an iPhone with iOS 17 or newer; see `docs/device-test.md`.

## 0.2.1

For logins that check the browser or continue in another app, such as ELSTER with ElsterSecure. Only the example app and the documentation change; the plugin itself is unchanged.

- The web view of the example app presents itself to a page as the system browser (Safari on iOS, Chrome on Android). ELSTER, which also runs the login of "Mein Unternehmenskonto", otherwise turns it away with "Nicht unterstützter Browser" (unsupported browser).
- The example app hands links to other apps, such as `elster-secure`, to the system and leaves the web view open. The scheme of `redirect_uri` in the login address still counts as the end of the login.
- The integration guide describes both in the sections "Services that check the browser" and "Login methods that use another app"; `EidLoginFlow` gets the parameter `appSchemes`.

A login with ElsterSecure is confirmed on an iPhone with iOS 27.2.1. On Android, both changes are untested.

## 0.2.0

Additions for apps that show their own screens. Nothing that existed changes.

- `AusweisAppNfc` (implemented by `MethodChannelAusweisAppNfc`) reports the NFC state of the device as `NfcStatus` (`unsupported`, `disabled`, `available`), without a running SDK. `openSettings()` opens the system's NFC settings on Android; on iOS, which has none, it does nothing and returns `false`.
- `FailureKind` sorts failure codes into `network`, `timeout`, `userCancelled`, `cardConnection` and `other`. It is available as `AuthResult.failureKind`, `ChangePinCompleted.failureKind`, `AusweisAppException.failureKind` and `FailureKind.fromReason`; the raw codes stay unchanged. The assignment follows the list of failure codes in the SDK documentation, which is now part of the repository (`AusweisApp-community/docs/failurecodes/failurecodes.rst`).
- `FakeAusweisAppNfc` in `package:flutter_ausweisapp/testing.dart` replaces the NFC state in tests.
- The example app shows the NFC state, a button to the NFC settings and the failure kind in its log.
- Documented: the SDK's Android package declares NFC as an optional feature, so an app with the plugin stays installable on devices without NFC.

The NFC functions have run on an iOS simulator only. On real devices they are untested on both platforms; see `docs/device-test.md`.

## 0.1.0

First version. The plugin integrates the AusweisApp SDK 2.6.3 into Flutter for Android and iOS and can:

- start and stop the SDK and send all 20 SDK commands as methods, including authentication, PIN change (also transport PIN), PIN, CAN and PUK, viewing and restricting access rights, certificate, status and cancellation,
- deliver all SDK messages as named events in a stream, unknown messages with the raw JSON,
- control the NFC reader mode on Android by itself,
- show the NFC dialog with custom texts on iOS and close it with `interrupt()`,
- read the `tcTokenURL` from an eID client link (`tcTokenUrlFromEidClientLink`),
- log commands and messages on request, with PIN, CAN, PUK and header values replaced by `***`,
- be tested without a device using `FakeAusweisAppTransport` (`package:flutter_ausweisapp/testing.dart`).

The plugin is licensed under the EUPL 1.2.

The Git tag `v0.0.1` marks the same code from before the version number was set to 0.1.0.

On iOS, the plugin has been tested on a real device; on Android, real NFC is still untested; see `docs/device-test.md`.
