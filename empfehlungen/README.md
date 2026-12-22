# Empfehlungspakete

Ein Empfehlungspaket beschreibt, wie ein Team Modelle wählen lässt: Datenschutz, Kosten, Tempo und die wichtigsten
Aufgaben. Es enthält keine Modellnamen. Jeder Node wählt damit aus seinen eigenen Modellen.

Laden: odAI Node › Routing › Modell nach Schwierigkeit › Assistent … › Paket importieren …

## Felder

| Feld | Werte |
| --- | --- |
| `format` | `1` |
| `id` | kurzer Name ohne Leerzeichen |
| `name`, `summary` | Anzeige |
| `privacy` | `localOnly` (alles im Haus), `redacted` (Cloud nur mit Ersetzen), `allowed` (Cloud erlaubt) |
| `budget` | `saving`, `balanced`, `quality` |
| `speed` | `fast`, `balanced`, `thorough` |
| `tasks` | Aufgaben, die als Kategorien dazukommen, z. B. `reviewContract`, `summarize`, `explainCode` |

Ein Paket macht Kategorien nur strenger, nie lockerer. Eigene Modelle je Kategorie bleiben.
