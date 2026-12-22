# Module bauen / Building modules

Ein Modul ist ein Ordner mit drei Dateien (Vorlage in [`vorlage/`](vorlage)):

| Datei | Inhalt |
|---|---|
| `modul.json` | Manifest: feste Kennung, Herausgeber, Name, Version, Speicherklasse, Rechte, Listen, Prüfsummen |
| `ansicht.json` | Wie odAI die Einträge zeigt |
| `anweisungen.md` | Was odAI für das Modul tun soll, in einfachen Sätzen |

## Manifest
- `id`: `<herausgeber>.<modul>`, zum Beispiel `de.beispiel.mein-modul`. Der Herausgeber hat mindestens zwei Teile (`de.beispiel`). Nur Kleinbuchstaben, Ziffern, Bindestriche und Punkte. Ändert sich nie.
- `storageClass`: `local` (nur dieses Gerät), `personal` (eigene iCloud) oder `company` (Node der Firma). Diskrete Module sind immer `local`.
- `permissions`: Datenquellen (`mail`, `calendar`, `reminders`, `files`, `projects`, `scan`, `shareSheet`) oder feste Operationen (Stufe 2). Kontakte und andere Module gibt es nicht.
- `files`: SHA-256 jeder Datei außer `modul.json`. Ausgeben mit `odai-module-check <ordner> --checksums`.
- `needsExtended`: `true`, wenn das Modul Skripte enthält (Stufe 3, nur auf Einladung).

## Prüfen
```bash
swift build -c release --package-path werkzeuge
werkzeuge/.build/release/odai-module-check modules/<herausgeber>/<modul>
```
Das Prüfprogramm liest nur und führt nichts aus. Es lehnt ab: Verknüpfungen, Programmdateien, Dateien über 5 MB,
Pakete über 20 MB, Dateien ohne oder mit falscher Prüfsumme, verschwiegene Skripte. Mögliche Personendaten
(Mail-Adressen außer example.com/beispiel.de, Telefonnummern) meldet es als Hinweis.
