# Ein Modul einreichen / Submitting a module

> Im Aufbau: Wir nehmen noch keine Module an. / Work in progress: not accepting modules yet.

1. In odAI Pro in der Werkstatt prüfen und exportieren, oder selbst bauen nach [MODULE-BAUEN.md](MODULE-BAUEN.md).
2. Den Ordner nach `modules/<herausgeber>/<modul>/` legen. Beim ersten Modul auch `modules/<herausgeber>/herausgeber.json` mit deiner GitHub-Kontonummer (ausgeben: `gh api user --jq .id`) und je Modul Beschreibung auf Deutsch und Englisch samt Symbol, Aufbau in [MODULE-BAUEN.md](MODULE-BAUEN.md#herausgeber-und-beschreibung).
3. Pull Request öffnen und die Häkchen in der Vorlage setzen.
4. Der Prüf-Ablauf läuft automatisch, liest nur und führt nichts aus. Danach sieht ein Mensch das Modul an.

Es gelten die [Galerie-Regeln](REGELN.md). Kurz gesagt:
- Du bist mindestens 18 Jahre alt oder deine Eltern haben zugestimmt.
- MIT für alles im Modul. Fremde Bilder und Texte nur mit Apache-2.0, BSD, CC BY 4.0 oder CC0, mit Quelle, Urheber, Lizenztext und Änderungen in `QUELLEN.md`. Eine vorhandene NOTICE-Datei legst du bei.
- Keine echten Personendaten, auch nicht in Beispielen. Beispiel-Adressen nur mit example.com oder beispiel.de.
- Ein Pull Request je Modul oder Update.
- Ein Wechsel des Herausgebers oder mehr Rechte heißt: Alle, die das Modul nutzen, werden neu gefragt.
- Stufe 3 nur auf Einladung: zuerst das Formular „Stufe 3 anfragen“. Fehlt dir eine Netz-Operation (Stufe 2): Formular „Operation vorschlagen“.

English: put your module under `modules/<publisher>/<module>/`, add `herausgeber.json` with your numeric GitHub account ID and a German and English description plus symbol for each module, open a pull request and tick the boxes. The [gallery rules](REGELN.md) apply: you are at least 18 or your parents have agreed, your own content is MIT, third-party content is listed in `QUELLEN.md` with source, author, license text and changes, and there is no real personal data.
