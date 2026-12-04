# Änderungen

English version: [CHANGELOG.md](CHANGELOG.md)

## 0.4.0

Ein Stoppen des SDK, das nicht endet, sperrt die eID nicht mehr ohne Hinweis, und nur noch ein `AusweisApp` nutzt das SDK zur gleichen Zeit.

- Neuer Fehlercode `restart_required`: Ist ein Stoppen des SDK seit 10 Sekunden nicht fertig, scheitert `start()` sofort mit `AusweisAppStartException` und `stop()` mit `AusweisAppTransportException`, beide mit diesem Code, statt nach 15 Sekunden mit `timeout`. Das alte SDK läuft weiter; bitten Sie die Nutzerin oder den Nutzer, die App neu zu starten. Endet das Stoppen doch noch, funktioniert `start()` wieder. `failureKind` bleibt `other`.
- Ein Stoppen, während schon ein Stoppen des SDK läuft, wartet jetzt auf dieses, statt ein weiteres einzureihen. Vorher konnten ein Stoppen oder ein Start hinter zwei langsamen Stopps mit `restart_required` scheitern, obwohl keines hing.
- Geändertes Verhalten: Ruft ein weiteres `AusweisApp` `start()` auf, übernimmt es das SDK. Das bisherige erhält `Disconnected`, auch unter iOS; sein `isRunning` wird `false`, seine Befehle werfen `AusweisAppNotRunningException`, und ein noch laufendes `start()` des bisherigen scheitert mit `start_failed`. Vorher behielt das ältere `isRunning` und sendete seine Befehle in die Sitzung des neueren. Ein `AusweisApp`, das mit `stop()` oder `dispose()` beendet wurde, erhält kein `Disconnected`. Ein Ablauf, den das bisherige gestartet hat, läuft im SDK weiter; rufen Sie bei Bedarf vorher `cancel()` auf.
- README: Die Verzögerung, mit der Android den SDK-Dienst neu startet, ist korrigiert (auf einem Pixel 5 zunächst 1 Sekunde), die bekannte Einschränkung bei PIN, CAN und PUK nennt unter Android den Kotlin-String, und der Abschnitt „SDK-Update“ verlangt den Abgleich der iOS-C-Funktionen mit dem Header.

## 0.3.3

Das Plugin ist jetzt auch unter Android auf einem echten Gerät geprüft. Der Code des Plugins bleibt unverändert.

- `docs/geraetetest.md` hält die Ergebnisse auf einem Pixel 5 mit Android 14 und einem echten Personalausweis fest. Bestätigt sind Lesen der Karte, falsche PIN, CAN, Abbruch, Hintergrund, Drehen des Bildschirms, ausgeschaltetes NFC und fehlendes Netz; eine Anmeldung gegen einen Produktivdienst ist unter Android noch offen.
- Der Integrationsleitfaden erhält den Abschnitt „Verhalten unter Android, das Sie einplanen müssen“: Bei ausgeschaltetem NFC wartet das SDK nach `InsertCardRequested` weiter und meldet nichts, fragen Sie `nfc.status()` deshalb selbst ab; fehlt der Ausweis beim Senden der PIN, fragt das SDK mit `InsertCardRequested` erneut, und `Paused` kam nicht vor.

## 0.3.2

GitHub erkennt die Lizenz des Repositorys wieder als EUPL 1.2. Der Code des Plugins bleibt unverändert.

- Der Hinweis oben in `LICENSE` steht in einer Zeile: „Copyright © 2026 Open Reply GmbH. Licensed under the EUPL 1.2. Source code:“ und die Adresse des Repositorys. Mit den vier Zeilen aus 0.3.1 zeigte GitHub die Lizenz als „Other“ an, weil seine Erkennung am Dateianfang nur Copyright-Zeilen und den Titel entfernt. Die Lizenzliste einer App zeigt dieselben Angaben wie mit 0.3.1, jetzt in einer Zeile.

## 0.3.1

Die Datei `LICENSE` beginnt jetzt mit dem Urheberrechtshinweis. Der Code des Plugins bleibt unverändert.

- Über dem Lizenztext nennt `LICENSE` das Plugin, den Rechteinhaber Open Reply GmbH, die Lizenz (EUPL 1.2) und die Adresse des Quellcodes. Die Lizenzliste einer App übernimmt die Datei unverändert aus dem Build, deshalb zeigt der Eintrag des Plugins jetzt diese Zeilen. Die Lizenzseite von Flutter (`showLicensePage`) bekommt sie mit dem nächsten Build; eine App, die eine aus dem Build erzeugte Liste in ihrem Repository ablegt, muss sie neu erzeugen.

## 0.3.0

Apps mit iOS 16 als Mindestversion können das Plugin jetzt einbinden. Der Online-Ausweis funktioniert weiterhin erst ab iOS 17, weil das SDK es braucht; unter iOS 16 meldet das Plugin ihn als nicht verfügbar. Unter Android und unter iOS 17 oder neuer ändert sich für die App nichts.

- Das Swift Package des Plugins verlangt iOS 16.0 statt 17.0.
- Unter iOS 16 gibt `AusweisAppNfc.status()` `unsupported` zurück, und `start()` scheitert mit `AusweisAppStartException` (Code `start_failed`, „The AusweisApp SDK needs iOS 17 or newer.“).
- Das Binary des SDK nutzt Funktionen der Systembibliotheken, die es unter iOS 16 nicht gibt; eine App, die es beim Start lädt, würde unter iOS 16 nicht starten. Die App lädt das SDK deshalb nicht mehr beim Start: Das Framework bleibt eingebettet, und das Plugin öffnet es zur Laufzeit beim ersten `start()` unter iOS 17 oder neuer. Dafür gibt das Swift Package beim Linken der App das Linker-Flag `-dead_strip_dylibs` mit; was das für andere Frameworks der App bedeutet, beschreibt die README im Abschnitt „Einrichtung iOS“.
- Das Deployment Target der Beispiel-App ist 16.0.

Geprüft: Eine App mit Deployment Target 16.0 lässt sich bauen und lädt `AusweisApp2.framework` nicht beim Start. Auf einem iOS-26.5-Simulator laufen die Integrationstests für den Transport, den NFC-Status und eine Authentisierung mit der Simulator-Karte mit dem zur Laufzeit geöffneten SDK durch. Noch nicht geprüft: ein iPhone mit iOS 16 (Xcode 27.2 bietet keinen iOS-16-Simulator), ein Upload einer App mit Deployment Target 16.0 zu App Store Connect und das geänderte Laden des SDK auf einem iPhone mit iOS 17 oder neuer; siehe `docs/geraetetest.md`.

## 0.2.1

Für Logins, die den Browser prüfen oder in einer anderen App weiterlaufen, zum Beispiel ELSTER mit ElsterSecure. Es ändern sich nur die Beispiel-App und die Dokumentation; das Plugin selbst bleibt unverändert.

- Die Web-Ansicht der Beispiel-App gibt sich einer Seite gegenüber als Systembrowser aus (Safari unter iOS, Chrome unter Android). ELSTER, das auch den Login von „Mein Unternehmenskonto“ betreibt, weist sie sonst mit „Nicht unterstützter Browser“ ab.
- Die Beispiel-App übergibt Links für andere Apps, zum Beispiel `elster-secure`, an das System und lässt die Web-Ansicht offen. Das Schema von `redirect_uri` in der Login-Adresse gilt weiterhin als Ende des Logins.
- Der Integrationsleitfaden beschreibt beides in den Abschnitten „Dienste, die den Browser prüfen“ und „Login-Verfahren, die eine andere App nutzen“; `EidLoginFlow` bekommt den Parameter `appSchemes`.

Ein Login mit ElsterSecure ist auf einem iPhone mit iOS 27.2.1 bestätigt. Unter Android sind beide Änderungen ungetestet.

## 0.2.0

Ergänzungen für Apps, die eigene Screens zeigen. Nichts Bestehendes ändert sich.

- `AusweisAppNfc` (umgesetzt von `MethodChannelAusweisAppNfc`) meldet den NFC-Zustand des Geräts als `NfcStatus` (`unsupported`, `disabled`, `available`), ohne laufendes SDK. `openSettings()` öffnet unter Android die NFC-Einstellungen des Systems; unter iOS, das keine hat, tut der Aufruf nichts und gibt `false` zurück.
- `FailureKind` ordnet Fehlercodes den Klassen `network`, `timeout`, `userCancelled`, `cardConnection` und `other` zu. Es gibt sie als `AuthResult.failureKind`, `ChangePinCompleted.failureKind`, `AusweisAppException.failureKind` und `FailureKind.fromReason`; die rohen Codes bleiben unverändert. Die Zuordnung folgt der Liste der Fehlercodes in der SDK-Dokumentation, die jetzt Teil des Repositorys ist (`AusweisApp-community/docs/failurecodes/failurecodes.rst`).
- `FakeAusweisAppNfc` in `package:flutter_ausweisapp/testing.dart` ersetzt den NFC-Zustand in Tests.
- Die Beispiel-App zeigt den NFC-Zustand, einen Knopf zu den NFC-Einstellungen und die Fehlerklasse in ihrem Protokoll.
- Dokumentiert: Das Android-Paket des SDK trägt NFC als optionale Fähigkeit ein; eine App mit dem Plugin bleibt also auf Geräten ohne NFC installierbar.

Die NFC-Funktionen sind nur auf einem iOS-Simulator gelaufen. Auf echten Geräten sind sie auf beiden Plattformen ungeprüft; siehe `docs/geraetetest.md`.

## 0.1.0

Erste Fassung. Das Plugin bindet das AusweisApp-SDK 2.6.3 für Android und iOS in Flutter ein und kann:

- das SDK starten und stoppen und alle 20 Kommandos des SDK als Methoden senden, darunter Authentisierung, PIN-Änderung (auch Transport-PIN), PIN, CAN und PUK, Zugriffsrechte ansehen und einschränken, Zertifikat, Status und Abbruch,
- alle Nachrichten des SDK als benannte Ereignisse in einem Stream liefern, unbekannte Nachrichten mit dem Roh-JSON,
- den NFC-Lesemodus unter Android selbst steuern,
- unter iOS den NFC-Dialog mit eigenen Texten zeigen und mit `interrupt()` schließen,
- die `tcTokenURL` aus einem eID-Client-Link lesen (`tcTokenUrlFromEidClientLink`),
- Kommandos und Nachrichten auf Wunsch mitschreiben, wobei PIN, CAN, PUK und Header-Werte durch `***` ersetzt werden,
- mit `FakeAusweisAppTransport` (`package:flutter_ausweisapp/testing.dart`) ohne Gerät getestet werden.

Das Plugin steht unter der EUPL 1.2.

Der Git-Tag `v0.0.1` bezeichnet denselben Code, bevor die Versionsnummer auf 0.1.0 gesetzt wurde.

Unter iOS ist das Plugin auf einem echten Gerät geprüft, unter Android ist echtes NFC noch ungetestet; siehe `docs/geraetetest.md`.
