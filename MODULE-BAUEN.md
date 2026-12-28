# Module bauen / Building modules

Ein Modul ist ein Ordner mit drei Dateien (Vorlage in [`vorlage/`](vorlage)):

| Datei | Inhalt |
|---|---|
| `modul.json` | Manifest: feste Kennung, Herausgeber, Name, Version, Speicherklasse, Rechte, Listen, Prüfsummen |
| `ansicht.json` | Wie odAI die Einträge zeigt |
| `anweisungen.md` | Was odAI für das Modul tun soll, in einfachen Sätzen |

## Manifest
- `id`: `<herausgeber>.<modul>`, zum Beispiel `de.beispiel.mein-modul`. Der Herausgeber hat mindestens zwei Teile (`de.beispiel`). Nur Kleinbuchstaben, Ziffern, Bindestriche und Punkte. Ändert sich nie.
- `name`: Name auf Deutsch. `nameEN` (freiwillig, höchstens 60 Zeichen): Name in allen anderen Sprachen, zum Beispiel `"name": "Konten und Bank", "nameEN": "Accounts and Banking"`. Fehlt er, gilt überall `name`.
- `storageClass`: `local` (nur dieses Gerät), `personal` (eigene iCloud) oder `company` (Node der Firma). Diskrete Module sind immer `local`.
- `permissions`: Datenquellen (`mail`, `calendar`, `reminders`, `files`, `projects`, `scan`, `shareSheet`, `bankStatement`) oder feste Operationen (Stufe 2). Kontakte und andere Module gibt es nicht.
- `files`: SHA-256 jeder Datei außer `modul.json`. Ausgeben mit `odai-module-check <ordner> --checksums`.
- `bankStatement`: Kontoauszüge, die die Person selbst öffnet (CSV, CAMT.052/053). Nur lesen, `write` ist nicht erlaubt.
- `needsExtended`: `true`, wenn das Modul Skripte enthält (Stufe 3, nur auf Einladung).

## Herausgeber und Beschreibung
Neben deinen Modulen liegt `modules/<herausgeber>/herausgeber.json`. Die Beschreibung steht dort und nicht im Paket. Fehlt für ein Modul eine Angabe, entsteht kein Katalog.

```json
{
  "account": 1234567,
  "modules": {
    "mein-modul": { "de": "Was es tut, in einem Satz.", "en": "What it does, in one sentence.", "symbol": "square.grid.2x2" }
  }
}
```

- `account`: deine feste GitHub-Kontonummer, nicht dein Name.
- `modules`: je Modul der Ordnername, dazu `de` und `en` (je eine Zeile, höchstens 200 Zeichen) und `symbol` (Name eines SF-Symbols, höchstens 64 Zeichen: Kleinbuchstaben, Ziffern und Punkte).

English: `herausgeber.json` sits next to your modules and needs your numeric GitHub account ID and, for each module folder, `de`, `en` (one line, up to 200 characters each) and `symbol` (an SF Symbol name). `nameEN` in `modul.json` is the optional name for every language except German.

## Ansicht
`ansicht.json` hat `format` (1), `titel` und `listen`. Unbekannte Angaben lehnt das Prüfprogramm ab. Texte sind eine Zeichenkette oder `{"de": "…", "en": "…"}`.

Je Seite: `liste` (Kennung aus dem Manifest, sonst `default`), `darstellung` (`liste` oder `uebersicht`), `felder` (nur bei `liste`) und auf Wunsch `titel`, `nur` (eine Ja/Nein-Angabe wie `regelmaessig`) und `bausteine`. Dieselbe Liste darf auf mehreren Seiten stehen, dann braucht jede einen eigenen `titel`.

| Baustein (`art`) | Angaben |
|---|---|
| `monatswahl` | `feld`: ein Datum |
| `summe` | `titel`, `feld`: ein Betrag, `vorzeichen`: `alle`, `plus` oder `minus` |
| `gruppe` | `feld`: ein Textfeld, dazu `summe` (ein Betrag) und `anzahl` (`true`/`false`) |
| `detail` | `felder` |
| `hinweis` | `text` |
| `kennzahl` | nur Übersicht: `titel`, `rechnung` (`summe`, `schnitt`, `anstieg` mit `feld`, oder `anzahl`), dazu `vorzeichen` und `nur` |
| `balkenzeit` | nur Übersicht: `titel`, `zeit` (ein Datum), dazu `feld`, `vorzeichen`, `teilen` (eine Ja/Nein-Angabe, ergibt zwei Reihen) und `schnitt` (`true`/`false`) |
| `balkengruppe` | nur Übersicht: `titel`, `gruppe` (ein Textfeld), dazu `feld` und `vorzeichen` |
| `stufenlinie` | nur Übersicht: `titel`, `gruppe`, `feld`; zeigt regelmäßige Beträge, die gestiegen sind |

`summe`, `gruppe` und `detail` gibt es nur in einer Liste. Fehlt bei Balken `feld`, zählt odAI Einträge.

Felder: `titel`, `faellig`, `erledigt`. Mit `bankStatement` dazu `datum`, `wertstellung`, `betrag`, `waehrung`, `empfaenger`, `zweck`, `buchungstext`, `konto`, `kategorie`, `regelmaessig`, `bisher`. Gerechnet wird in odAI.

## Prüfen
```bash
swift build -c release --package-path werkzeuge
werkzeuge/.build/release/odai-module-check modules/<herausgeber>/<modul>
```
Das Prüfprogramm liest nur und führt nichts aus. Es lehnt ab: Verknüpfungen, Programmdateien, Dateien über 5 MB,
Pakete über 20 MB, Dateien ohne oder mit falscher Prüfsumme, verschwiegene Skripte. Mögliche Personendaten
(Mail-Adressen außer example.com/beispiel.de, Telefonnummern) meldet es als Hinweis.
