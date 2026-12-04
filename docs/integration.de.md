# Das Plugin in eine App einbinden

English version: [integration.md](integration.md)

Diese Anleitung richtet sich an Entwicklerinnen und Entwickler, die `flutter_ausweisapp` in eine bestehende Flutter-App einbauen, deren Login über eine Webseite läuft, zum Beispiel über einen Identity-Provider, der den Online-Ausweis als Anmeldeweg anbietet. Sie beschreibt, was die App um das Plugin herum bauen muss. Die API des Plugins und die Einrichtung der Plattformen stehen in der [README](../README.de.md).

## Was sich für die App ändert

Ohne das Plugin übergibt die Login-Seite den Ausweis-Schritt an die separate AusweisApp. Mit dem Plugin erledigt die App diesen Schritt selbst:

1. Die App öffnet die Login-Seite in einer eingebetteten Web-Ansicht.
2. Wählt die Nutzerin oder der Nutzer den Online-Ausweis, navigiert die Seite zu einem eID-Client-Link (`…/eID-Client?tcTokenURL=https://…`). Die App fängt diese Navigation ab und gibt die `tcTokenURL` an das Plugin.
3. Das Plugin meldet, was das SDK braucht: die Bestätigung der Zugriffsrechte, den Ausweis, die PIN. Die App zeigt dafür ihre eigenen Screens.
4. Am Ende der Authentisierung liefert das SDK eine Adresse. Die App öffnet sie in derselben Web-Ansicht, damit der Dienst das Ergebnis in der Sitzung erfährt, die den Login begonnen hat.
5. Die Login-Seite schließt ab und leitet auf das eigene Schema der App weiter (zum Beispiel `com.example.app:/oauth2redirect?code=…`). Die App fängt auch diese Navigation ab und schließt ihren Login mit dem Code ab, wie bisher.

Dieser Ablauf ist auf einem iPhone mit einem echten Personalausweis gegen einen Produktivdienst bis zur Weiterleitung in Schritt 5 gelaufen; siehe [geraetetest.md](geraetetest.md). Ob ein bestimmter Dienst ihn zulässt, müssen Sie mit dessen Betreiber klären.

## Voraussetzungen

| Voraussetzung | Wert |
| --- | --- |
| Flutter | 3.41 oder neuer (Dart 3.11) |
| Android | `minSdk` 28 (Android 9), Geräte mit Extended-Length-NFC |
| iOS | Deployment Target 16.0 (der Online-Ausweis funktioniert ab iOS 17.0), Swift Package Manager für die App eingeschaltet, NFC-Entitlement |
| Login | die Login-Seite läuft in einer Web-Ansicht, die die App steuert |

Zwei davon sind Entscheidungen für das Produkt, nicht nur Einstellungen:

- **iOS 17.** Das SDK läuft auf älteren Versionen nicht. Eine App mit Deployment Target 16.0 läuft unter iOS 16 weiter, kann dort aber den Online-Ausweis nicht anbieten: `AusweisAppNfc.status()` gibt `unsupported` zurück. Die App bietet dann ihre anderen Anmeldewege an. Ob das auf einem echten iPhone mit iOS 16 funktioniert, ist noch ungeprüft; siehe README, Abschnitt „Einrichtung iOS“.
- **Web-Ansicht statt Systembrowser.** Login-Bibliotheken, die den Systembrowser öffnen (`ASWebAuthenticationSession` unter iOS, Custom Tabs unter Android), lassen die App den eID-Client-Link nicht sehen. Der Login muss in einer Web-Ansicht wie `webview_flutter` laufen, und die App übernimmt die Weiterleitung und den Token-Tausch selbst.

## 1. Abhängigkeit eintragen

Das Plugin liegt nicht auf pub.dev. Verweisen Sie auf das Git-Repository und legen Sie einen Tag fest:

```yaml
dependencies:
  flutter_ausweisapp:
    git:
      url: https://github.com/OpenReplyDE/flutter_ausweisapp.git
      ref: v0.3.3
```

Das Repository ist öffentlich; Build-Rechner brauchen dafür keinen eingerichteten Zugriff. Legen Sie einen Tag fest und keinen Branch, damit sich ein Build nicht ohne Änderung in Ihrer `pubspec.yaml` ändert.

## 2. Plattformen einrichten

Folgen Sie den Abschnitten „Einrichtung Android“ und „Einrichtung iOS“ in der [README](../README.de.md). In Kürze:

- Android: `minSdk = 28`; eine eigene `Application`-Klasse überspringt ihre Initialisierung in dem Prozess, dessen Name auf `ausweisapp2_service` endet.
- iOS: Swift Package Manager in der `pubspec.yaml` der App einschalten, Deployment Target 16.0 oder neuer, NFC-Entitlement `TAG` und die beiden `Info.plist`-Einträge.

Plugins der App, die noch kein Swift Package anbieten, bindet Flutter weiterhin über CocoaPods ein.

## 3. Den Login-Ablauf bauen

Die folgende Klasse enthält den ganzen Ablauf. Sie braucht neben dem Plugin die Pakete `webview_flutter` und `url_launcher`. Die Callbacks stehen für die eigenen Screens der App und für ihren bestehenden Token-Tausch.

```dart
import 'dart:async';

import 'package:flutter_ausweisapp/flutter_ausweisapp.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

enum EidInput { pin, can, puk }

/// Führt einen Web-Login aus und übergibt dessen Ausweis-Schritt an das
/// AusweisApp-SDK.
class EidLoginFlow {
  EidLoginFlow({
    required this.loginUrl,
    required this.redirectScheme,
    required this.onAccessRights,
    required this.onCardNeeded,
    required this.onInput,
    required this.onRedirect,
    required this.onNfcUnavailable,
    required this.onFailed,
    this.appSchemes = const {},
    this.nfc = const MethodChannelAusweisAppNfc(),
  });

  /// Die vollständige Login-Adresse des Dienstes mit allen Parametern.
  final Uri loginUrl;

  /// Das Schema der Redirect-Adresse der App, zum Beispiel `com.example.app`.
  final String redirectScheme;

  /// Zugriffsrechte zeigen; danach `eid.accept()` oder `eid.cancel()`.
  final void Function(AccessRights rights) onAccessRights;

  /// Bitten, den Ausweis an das Gerät zu halten.
  final void Function() onCardNeeded;

  /// Eingabe-Screen zeigen; danach `eid.setPin`, `setCan` oder `setPuk`.
  final void Function(EidInput input, int? retryCounter) onInput;

  /// Der Login ist fertig: Die Adresse trägt den Code für den Token-Tausch.
  final void Function(Uri redirect) onRedirect;

  /// Das Gerät kann den Ausweis gerade nicht lesen: [status] ist
  /// `NfcStatus.unsupported` oder, unter Android, `NfcStatus.disabled`.
  final void Function(NfcStatus status) onNfcUnavailable;

  /// Die Authentisierung ist gescheitert oder wurde abgebrochen. [kind]
  /// bestimmt den Text; [code] ist der rohe Code für den Support.
  final void Function(FailureKind kind, String? code) onFailed;

  /// Die Schemas anderer Apps, die die Login-Seite öffnen darf, zum Beispiel
  /// `elster-secure` für einen Login mit ElsterSecure.
  final Set<String> appSchemes;

  /// Der NFC-Zustand des Geräts; Tests übergeben ein `FakeAusweisAppNfc`.
  final AusweisAppNfc nfc;

  final eid = AusweisApp();
  late final WebViewController web = WebViewController()
    ..setJavaScriptMode(JavaScriptMode.unrestricted)
    ..setNavigationDelegate(
      NavigationDelegate(onNavigationRequest: _onNavigation),
    );
  StreamSubscription<AusweisAppEvent>? _events;

  Future<void> start() async {
    // Vor start() abonnieren, damit kein Ereignis verloren geht.
    _events = eid.events.listen(_onEvent);
    await eid.start();
    await web.loadRequest(loginUrl);
  }

  NavigationDecision _onNavigation(NavigationRequest request) {
    final url = Uri.tryParse(request.url);
    if (url == null) return NavigationDecision.navigate;

    // Die Seite will den Ausweis-Client starten: Das SDK übernimmt.
    final tcTokenUrl = tcTokenUrlFromEidClientLink(url);
    if (tcTokenUrl != null) {
      unawaited(_startScan(tcTokenUrl));
      return NavigationDecision.prevent;
    }

    // Die Login-Seite ist fertig und leitet an die App weiter.
    if (url.scheme == redirectScheme) {
      onRedirect(url);
      return NavigationDecision.prevent;
    }

    // Die Seite verlinkt eine andere App: Das System öffnet sie, die Seite bleibt.
    if (appSchemes.contains(url.scheme)) {
      unawaited(launchUrl(url, mode: LaunchMode.externalApplication));
      return NavigationDecision.prevent;
    }
    return NavigationDecision.navigate;
  }

  /// Startet die Authentisierung, wenn das Gerät den Ausweis gerade lesen
  /// kann.
  Future<void> _startScan(Uri tcTokenUrl) async {
    final status = await nfc.status();
    if (status != NfcStatus.available) {
      onNfcUnavailable(status);
      return;
    }
    await eid.startAuthentication(tcTokenUrl: tcTokenUrl);
  }

  void _onEvent(AusweisAppEvent event) {
    switch (event) {
      case AccessRightsRequested(:final rights):
        onAccessRights(rights);
      case InsertCardRequested():
        onCardNeeded();
      case PinRequested(:final reader):
        unawaited(eid.interrupt()); // schließt unter iOS den NFC-Dialog
        onInput(EidInput.pin, reader.card?.retryCounter);
      case CanRequested():
        unawaited(eid.interrupt());
        onInput(EidInput.can, null);
      case PukRequested():
        unawaited(eid.interrupt());
        onInput(EidInput.puk, null);
      case AuthenticationCompleted(:final result):
        // Die Adresse meldet dem Dienst das Ergebnis, auch einen Fehlschlag.
        if (result.url case final url?) unawaited(web.loadRequest(url));
        if (result.failureKind case final kind?) onFailed(kind, result.reason);
      case AuthenticationStartFailed(:final error):
        onFailed(FailureKind.other, error);
      default:
        break;
    }
  }

  Future<void> dispose() async {
    await _events?.cancel();
    await eid.stop();
    await eid.dispose();
  }
}
```

Zeigen Sie die Web-Ansicht mit `WebViewWidget(controller: flow.web)`, solange die Nutzerin oder der Nutzer auf der Login-Seite ist, und die eigenen Screens der App, solange das SDK arbeitet. Setzen Sie `developerMode` für einen Produktivdienst nicht; das SDK lehnt ihn dort ab.

Die Klasse fragt den NFC-Zustand in dem Moment ab, in dem die Seite den Ausweis-Schritt startet. Hat das Gerät kein NFC oder ist NFC ausgeschaltet, startet sie die Authentisierung nicht, und die Web-Ansicht bleibt auf der Login-Seite. Zeigen Sie bei `NfcStatus.disabled` einen Knopf, der `flow.nfc.openSettings()` aufruft; ist NFC eingeschaltet, wählt die Nutzerin oder der Nutzer den Ausweis auf der Seite erneut. `flow.start()` reicht die `AusweisAppStartException` von `eid.start()` durch; ihr `failureKind` ist `timeout` oder `other`. Bitten Sie die Nutzerin oder den Nutzer bei Code `restart_required`, die App neu zu starten, statt einen neuen Versuch anzubieten.

### Dienste, die den Browser prüfen

Manche Dienste prüfen den Browser auf dem Server und weisen eine Web-Ansicht ab. ELSTER, das auch den Login von „Mein Unternehmenskonto“ betreibt, zeigt dann statt der Login-Seite seinen Konfigurations-Assistenten mit „Nicht unterstützter Browser“. Der Grund ist der User-Agent der Web-Ansicht: Unter iOS fehlen ihm die Angaben `Version/…` und `Safari/…`, die Safari sendet, und unter Android enthält er `Version/4.0`, was die Prüfung als sehr alten Safari liest.

Muss die App mit einem solchen Dienst funktionieren, geben Sie der Web-Ansicht den User-Agent des Systembrowsers. Diese Funktion wandelt ihn um:

```dart
import 'dart:io' show Platform;

/// Macht aus dem User-Agent einer Web-Ansicht den des Systembrowsers.
String browserUserAgent(String userAgent, {required String osVersion}) {
  if (userAgent.contains('Chrome/')) {
    return userAgent.replaceFirst(RegExp(r' Version/[\d.]+'), '');
  }
  if (!userAgent.contains('AppleWebKit/') || userAgent.contains('Safari/')) {
    return userAgent;
  }
  final version = RegExp(r'\d+\.\d+').firstMatch(osVersion)?.group(0);
  if (version == null) return userAgent;
  // Safari nennt die Version vor der Angabe Mobile, die einem iPad fehlt.
  final mobile = userAgent.indexOf(' Mobile/');
  final end = mobile < 0 ? userAgent.length : mobile;
  return '${userAgent.substring(0, end)} Version/$version'
      '${userAgent.substring(end)} Safari/604.1';
}
```

Setzen Sie ihn in `start()`, bevor die erste Seite lädt:

```dart
    final userAgent = await web.getUserAgent();
    if (userAgent != null) {
      await web.setUserAgent(
        browserUserAgent(userAgent, osVersion: Platform.operatingSystemVersion),
      );
    }
    await web.loadRequest(loginUrl);
```

Ein Dienst kann Web-Ansichten absichtlich abweisen. Klären Sie mit dessen Betreiber, ob er einen Login in einer Web-Ansicht zulässt.

### Login-Verfahren, die eine andere App nutzen

Manche Login-Verfahren laufen in einer anderen App weiter. Für einen Login mit ElsterSecure öffnet die Seite von ELSTER einen Link mit dem Schema `elster-secure`, die Nutzerin oder der Nutzer bestätigt den Login in der ElsterSecure-App, und danach läuft die Seite weiter. Eine Web-Ansicht folgt einem solchen Link nicht von selbst, auf der Seite passiert also nichts.

Die Klasse oben übergibt die Schemas aus `appSchemes` mit `launchUrl` aus dem Paket `url_launcher` an das System. Die Web-Ansicht lässt sie offen, weil die Seite dort auf die Bestätigung wartet:

```dart
final flow = EidLoginFlow(
  // …
  appSchemes: {'elster-secure'},
);
```

Nennen Sie die Schemas ausdrücklich, statt jedes unbekannte Schema zu übergeben; sonst entscheidet die Login-Seite, welche Apps Ihre App öffnet. `launchUrl` liefert `false`, wenn keine App den Link annimmt. Die Klasse wertet das nicht aus; zeigen Sie an dieser Stelle einen Hinweis, wenn Ihre App einen braucht.

Ein Login mit ElsterSecure braucht diese Übergabe und den User-Agent aus dem vorigen Abschnitt. Beobachtet auf einem iPhone mit iOS 27.2.1: Mit beidem funktioniert der Login mit ElsterSecure in der Beispiel-App. Android ist nicht getestet.

## 4. Den Login abschließen

`onRedirect` erhält die Redirect-Adresse mit den Parametern `code` und `state`. Ab hier ist nichts mehr ausweisspezifisch: Prüfen Sie `state` gegen den Wert, den die App gesendet hat, und tauschen Sie `code` am Token-Endpunkt zusammen mit dem PKCE-Verifier ein. `state` und die PKCE-Werte erzeugt die App selbst, wenn sie `loginUrl` zusammenbaut, weil in diesem Ablauf keine Login-Bibliothek das übernimmt.

## Was die Screens abdecken müssen

| Ereignis | Was die App zeigt | Danach |
| --- | --- | --- |
| vor dem Scan liefert `nfc.status()` den Wert `NfcStatus.unsupported` | den Hinweis, dass dieses Gerät den Ausweis nicht lesen kann (kein NFC) | nichts; der Ausweis-Schritt ist auf diesem Gerät nicht möglich |
| vor dem Scan liefert `nfc.status()` den Wert `NfcStatus.disabled` (nur Android) | den Hinweis, dass NFC ausgeschaltet ist, mit einem Knopf zu den Einstellungen | `nfc.openSettings()`; `nfc.status()` erneut abfragen, wenn die App in den Vordergrund zurückkehrt |
| `AccessRightsRequested` | die Daten, die der Dienst anfragt | `eid.accept()` oder `eid.cancel()` |
| `InsertCardRequested` | den Hinweis, den Ausweis an das Gerät zu halten | nichts; das SDK macht von selbst weiter |
| `PinRequested` | die PIN-Eingabe, mit `retryCounter`, wenn er unter 3 liegt | `eid.setPin(pin)` |
| `CanRequested` | die CAN-Eingabe (sechs Ziffern auf der Vorderseite des Ausweises) | `eid.setCan(can)` |
| `PukRequested` | die PUK-Eingabe (aus dem PIN-Brief) | `eid.setPuk(puk)` |
| `AuthenticationCompleted` mit `isSuccess == false` | einen Text nach `result.failureKind`: `network` für ein Verbindungsproblem, `timeout` für eine Zeitüberschreitung, `cardConnection` für einen bewegten oder entfernten Ausweis, `userCancelled` für einen Abbruch (meist ohne Fehlertext), `other` einen allgemeinen Text mit `result.reason` als Code für den Support | den Login neu beginnen |
| `AusweisAppStartException` mit Code `restart_required` aus `eid.start()` | einen Text, der zum Neustart der App auffordert | `eid.start()` nicht erneut aufrufen; es scheitert bis zum Neustart der App sofort |
| `AusweisAppStartException` mit einem anderen Code aus `eid.start()` | nach ihrem `failureKind`: `timeout` den Text zur Zeitüberschreitung, `other` den allgemeinen Text mit `code` | `eid.start()` erneut aufrufen |

Nach einer falschen PIN fragt das SDK erneut, mit niedrigerem `retryCounter`; bei 1 fragt es zuerst nach der CAN, bei 0 nach der PUK. Eine richtige PIN setzt den Zähler wieder auf 3.

Die Klassen und die Codes dahinter stehen im Abschnitt „Fehlerklassen“ der [README](../README.de.md). Das SDK hat keinen Code für ein Gerät, das offline ist; dieser Fall kommt zusammen mit anderen Verbindungsproblemen als `network` an. NFC-Zustände sind keine Fehler des SDK und kommen nie als Ereignis: Die App fragt sie selbst ab.

## Verhalten unter iOS, das Sie einplanen müssen

Auf einem iPhone 16 Pro mit iOS 27.2.1 beobachtet:

- Solange das SDK auf den Ausweis wartet oder ihn liest, zeigt das System seinen NFC-Dialog, und die App lässt sich darunter nicht bedienen. Die App braucht in diesem Zustand keinen eigenen Abbrechen-Knopf; abgebrochen wird im Dialog, und die App erhält `AuthenticationCompleted` mit `reason: User_Cancelled`.
- Der Dialog bleibt offen, wenn das SDK nach PIN, CAN oder PUK fragt. `eid.interrupt()` schließt ihn; deshalb ruft die Klasse oben es vor jeder Eingabe auf. Nach dem Senden der Eingabe erscheint der Dialog erneut, und der Ausweis wird noch einmal an das Gerät gehalten.
- Wird der Ausweis während des Lesens weggezogen, scheitert der Ablauf (`AuthenticationCompleted` ohne Erfolg). Der Login muss neu beginnen.
- Die Texte des Dialogs kommen über den Parameter `userInfoMessages` von `startAuthentication`.

## Verhalten unter Android, das Sie einplanen müssen

Unter Android gibt es keinen Systemdialog; die App zeigt ihren eigenen Hinweis, solange der Ausweis gelesen wird. Auf einem Pixel 5 mit Android 14 beobachtet:

- Die App bleibt während des ganzen Ablaufs bedienbar, auch während das SDK auf den Ausweis wartet. Ihr eigener Abbrechen-Knopf sendet `eid.cancel()`, und die App erhält `AuthenticationCompleted` mit `reason: User_Cancelled`.
- Fehlt der Ausweis beim Senden der PIN oder geht die Verbindung beim Auflegen verloren, fragt das SDK mit `InsertCardRequested` erneut und setzt von selbst fort, sobald der Ausweis wieder aufliegt. Die App zeigt dann wieder ihren Hinweis zum Ausweis; `Paused` kam nicht vor.
- Bei ausgeschaltetem NFC meldet das SDK nichts Eigenes und wartet nach `InsertCardRequested` weiter. Fragen Sie `nfc.status()` vor dem Scan ab und erneut, wenn die App in den Vordergrund zurückkehrt.
- Das Plugin liest den Ausweis nur, solange die App im Vordergrund ist. Verlässt die Nutzerin oder der Nutzer die App bei `InsertCardRequested` und kehrt zurück, wird der Ausweis wie gewohnt gelesen.

## Testen

- **Screens ohne Gerät:** `AusweisApp(transport: FakeAusweisAppTransport())` aus `package:flutter_ausweisapp/testing.dart` lässt Widget-Tests beliebige SDK-Nachrichten an die Screens der App schicken.
- **NFC-Zustände ohne Gerät:** `FakeAusweisAppNfc(nfcStatus: NfcStatus.disabled)` aus derselben Datei ersetzt den NFC-Zustand des Geräts, sodass sich die Screens für „Kein NFC“ und „NFC ausgeschaltet“ auf jedem Rechner testen lassen.
- **Ohne Ausweis:** Die Simulator-Karte des SDK funktioniert am Governikus-Testdienst mit `developerMode: true`; siehe „Simulator-Karte“ in der README.
- **Echte Ausweise** funktionieren nur gegen einen Produktivdienst und ohne Entwicklermodus. Testausweise der Test-PKI funktionieren gegen Testdienste.
- Die Beispiel-App in `example/` enthält den hier beschriebenen Ablauf als Testwerkzeug („Anmeldung im Browser“).

## Vor der Veröffentlichung

- [NOTICE.de.md](../NOTICE.de.md) lesen: Eine App, die das Plugin ausliefert, verbreitet das SDK und muss die Pflichten aus der EUPL erfüllen.
- Mit dem Betreiber des Login-Dienstes klären, ob der eingebettete Ablauf zulässig ist.
- Die App auf echten Geräten beider Plattformen testen. Die Prüfliste des Plugins steht in [geraetetest.md](geraetetest.md); unter Android ist dort eine vollständige Anmeldung gegen einen Produktivdienst noch offen.
