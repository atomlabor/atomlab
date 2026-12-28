# Anmite Touch

Macht den tragbaren Touch-Monitor **Anmite A140W05T** (14 Zoll, 1920 × 1200) am Mac bedienbar. Native App in Swift für Apple Silicon, ohne Treiber, ohne Kernel-Erweiterung und ohne Zusatzgerät. Ein USB-C-Kabel für Bild und Daten genügt.

## Gesten

| Finger | Wirkung |
|---|---|
| Tippen, doppelt, dreifach | Klick, Doppelklick, Dreifachklick |
| Ziehen | Scrollt mit Nachlauf, Antippen hält an |
| Ziehen an Titelleiste, Regler, Scrollbalken, Fensterkante | Verschiebt, regelt, ändert die Größe |
| Halten und loslassen | Kontextmenü |
| Halten und bewegen | Zieht Dateien und Markierungen |
| Doppeltippen, beim zweiten Mal liegen lassen und schieben | Zoomt (nach unten größer, nach oben kleiner) |
| Vom unteren Rand nach oben | Mission Control |
| Am unteren Rand entlang | Wechselt den Space |
| Vom rechten Rand herein | Mitteilungszentrale |
| Von der Ecke oben rechts herunter | Kontrollzentrum |
| Vom linken Rand herein | Zurück |

Randgesten, Tempo und Haltezeit lassen sich in den Einstellungen ändern.

## Installieren

1. `Anmite-Touch.zip` entpacken und **Anmite Touch** in den Ordner *Programme* ziehen.
2. Öffnen. Die App ist nicht von Apple beglaubigt, macOS blockiert sie deshalb beim ersten Mal: *Systemeinstellungen › Datenschutz & Sicherheit › Dennoch öffnen*.
3. Beide Rechte erteilen, die Schaltflächen dafür stehen im Fenster der App:
   - **Eingabeüberwachung**, um den Touchscreen zu lesen
   - **Gerätesteuerung und Datenzugriff** (macOS 27.0 bis 27.2), **System & App Protection Override** (ab 27.3) oder **Bedienungshilfen** (bis macOS 26), um zu klicken und zu scrollen
4. Monitor anschließen. Touch Up, UPDD und ähnliche Treiber vorher beenden.

## Warum nur ein Finger?

Der Touch-Chip (WCH, USB `27C0:0859`) kann zehn Finger, schickt einem Mac aber nur einen. Das entscheidet die Firmware des Monitors beim Einstecken, Software auf dem Mac kann es nicht ändern. Mehrere Projekte haben das unabhängig voneinander gemessen, zum Beispiel [TouchBridge für den A140W05T](https://github.com/thegroovex/Touchbridge), [TouchNext](https://github.com/vipincr/touch-bridge) und [TinyUSB #4346](https://github.com/hathach/tinyusb/issues/4346).

Die App fragt Multitouch bei jedem Verbinden trotzdem an. Meldet der Monitor mehrere Finger, etwa nach einem Firmware-Update des Herstellers, schaltet sie von selbst um: Zwei Finger scrollen und zoomen, drei oder vier öffnen Mission Control und wechseln Spaces.

## Saubere Ein-Finger-Signale

Im Mausmodus meldet der Chip auch Berührungen, die es nicht gab: Sprünge um Zentimeter, kurze Aussetzer und Phantome nach dem Loslassen. `SingleTouchTracker` filtert sie heraus. Geprüft ist das an fünf ausgezählten Aufzeichnungen desselben Chips in einem anderen Monitor: Statt 46 falscher Gesten bleiben 10.

Verhält sich dein Monitor merkwürdig, schreibt *Einstellungen › Monitor › Touch-Signale 20 Sekunden aufzeichnen* die Rohdaten in den Ordner *Downloads*.

## Selbst bauen

Die Command Line Tools genügen (`xcode-select --install`), Xcode ist nicht nötig. Nur `swift test` braucht Xcode.

```bash
swift test
scripts/package.sh                    # legt "Anmite Touch.app" nach dist/
"dist/Anmite Touch.app/Contents/MacOS/AnmiteTouch" --selftest
```

`--selftest` spielt Berichte im Format des Monitors ein und prüft, welche Ereignisse macOS wirklich zustellt. GitHub Actions baut und prüft die App, sobald sich die Versionsnummer in `Resources/Info.plist` ändert.

Ohne eigenes Zertifikat ist die App ad hoc signiert. Nach einem Update müssen die beiden Rechte dann neu erteilt werden. Mit `SIGN_IDENTITY="Name" scripts/package.sh` und einem selbst erstellten Code-Signing-Zertifikat bleiben sie erhalten.

## Aufbau

- `Sources/AnmiteTouchCore`: Berichte lesen, Gesten erkennen, Koordinaten umrechnen. Läuft auch unter Linux.
- `Sources/AnmiteTouch`: USB-HID, Bildschirme, Ereignisse, Menüleiste und Einstellungen.

## Dank

[Touch Up](https://github.com/shueber/Touch-Up) von Sebastian Hueber für die Idee. [smudge](https://github.com/dfjay/smudge) und [Mac Mouse Fix](https://github.com/noah-nuebling/mac-mouse-fix) für die Dokumentation der Trackpad-Ereignisse. [TouchBridge](https://github.com/thegroovex/Touchbridge) für das Berichtsformat des A140W05T. [TouchNext](https://github.com/vipincr/touch-bridge) für die Aufzeichnungen des Touch-Chips (MIT-Lizenz, Copyright 2026 theofanisv).

MIT-Lizenz. Kein Produkt von Anmite oder Apple.
