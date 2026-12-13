# Kladde Projektstatus

Stand: 13. Dezember 2026, Version 0.6.0; Änderungen danach stehen in
CHANGELOG.md unter „Unreleased“. Die Installation steht in README.md, die genaue
Syntax und Bedienung in manual/, die Abbildung auf LaTeX in LATEX-MAPPING.md.

## Aktueller Stand

Kladde ist ein LuaLaTeX-Paket für einen bewusst LaTeX-nahen Markdown-Dialekt,
ergänzt um eine texlua-CLI, die aus einer einzelnen Markdown-Datei ein PDF baut.
Kladde folgt CommonMark, außer wo LaTeX oder Folien etwas anderes brauchen.

Unterstützt werden Überschriften (ATX und Setext mit `===`), Absätze,
horizontale Linien, Hervorhebungen, Inline-Code, fenced Code und rohe
TeX-Blöcke, Listen als Container (auch alphabetisch, mit Startwert und als
Task-Listen), Zitate, Pipe-Tabellen, Zitationen nach Pandoc-Art, Mathematik,
rohe LaTeX-Umgebungen und -Kommandos, Inline-, Referenz- und Autolinks,
Bilder, referenzierte und Inline-Fußnoten sowie Fenced Divs und Spans mit
Attributen. HTML-Kommentare bleiben als Kommentare im generierten TeX
erhalten.

### Parser und AST

- Der Ablauf hat getrennte Stufen: Blockparser → Div-Baum und Auswahl nach
  Profil und Zielgruppe → Inline-Parsing → `lecture.structure` → Writer.
  Der AST enthält kein erzeugtes LaTeX; rohes TeX aus der Quelle bleibt als
  `Latex`/`LatexCmd` erhalten.
- Der Blockparser liest Zeile für Zeile: An jedem Zeilenanfang werden die
  Blockregeln in fester Reihenfolge versucht, der Rest ist Absatztext.
  Zitate und Listenpunkte lesen ihre Zeilen mit demselben Parser und kennen
  über eine Zeilenzuordnung ihre Quellzeilen; Divs funktionieren auch dort.
- Getypter AST in zwei Stufen: `nodes.RawBlock` vor und
  `nodes.Block`/`nodes.Inline` nach dem Inline-Parsing, dazu
  `nodes.Document`. Divs sind Container (`nodes.Div` mit `kind`, Argumenten
  und Kindern); ihre Darstellung (Umgebung, Spalten, Figure, Caption) legt
  erst der Writer fest. Der Writer verzweigt per `is` ohne Casts.
- Hervorhebungen löst ein Delimiter-Stack mit Unicode-Flanking und
  Dreierregel auf; alle Inline-Durchläufe teilen ein Platzhalterformat
  (`inline_tokens.tl`) und einen Baumdurchlauf (`nodes.children`).
- Quellbereiche hängen per Identität an den Knoten (`positions.tl`) und
  speisen Warnungen, `--check`, `--outline` und die Source Maps.
- `make parser-diff` vergleicht Rohblöcke, Warnungen und TeX mit einer
  git-Revision über Golden-Eingaben, CommonMark-Beispiele, ein Fuzz-Korpus
  und auf Wunsch weitere Texte (z. B. die Dissertation).

### Teal

- Alle Module in `src/kladde/` sind in Teal geschrieben. `make teal-gen` baut
  daraus ein einziges Bundle `kladde.lua`, das alle Module per
  `package.preload` registriert. Nur das Bundle ist committet (als
  `linguist-generated`). Paket und Overleaf-ZIP bestehen zur Laufzeit aus
  `kladde.sty` und `kladde.lua` und brauchen kein Teal.
- Die CLI in `src/cli/` (Hauptmodul `kladde-cli.tl` mit den Modulen
  `options`, `templates`, `builds`, `stage`, `inspect`, `log`, `json` und
  `system`) wird ebenso zu einem ausführbaren Bundle `kladde-cli.lua`
  gebündelt und committet. Das ganze Projekt ist in einer Sprache
  geschrieben.
- Teal 0.24.1 ist gepinnt. Ohne `tl` im `PATH` wird es per texlua nach
  `.luarocks/` gebootstrappt. Compiler-Einstellungen liegen in `tlconfig.lua`,
  LuaTeX-Globals (`kpse`, `tex`, `texio`, `status`) in `src/luatex.d.tl`.
- `make teal-check` schlägt fehl, wenn das committete Bundle von den Quellen
  abweicht. `make dist` prüft das und führt vor dem Packen die Tests aus.
- Die Version steht nur im Makefile; `bundle.lua` setzt sie ein. Der
  Cache-Schlüssel ist ein Fingerabdruck des Bundles, eine Cache-Versionskennung
  wird nicht mehr von Hand gepflegt.
- Optionen von Paket, CLI, Kopfblock und Konverter beschreibt eine Tabelle in
  `src/kladde/settings.tl`; `kladde.sty` und die CLI leiten ihre Optionen
  daraus ab.

### CLI und Vorlesungen

- `kladde notes.md` baut ein PDF ohne eigenes LaTeX-Projekt. Die CLI ist
  ein texlua-Skript (macOS und Linux); Installation per `make install-cli`
  aus dem Checkout oder mit dem TeX-Live-Archiv. Sie schreibt Englisch,
  sofern Sprache, Kopfblock oder `.kladde`-Datei nichts anderes sagen.
- `--check`, `--outline`, `--json`, `--png` und `--explain-log` unterstützen
  Editoren und Agenten (siehe `editors/`): Diagnosen mit Markdown-Zeile,
  Gliederung, LaTeX-Fehler und Overfull-Boxen zurück auf die Quelle
  abgebildet, Vorschaubilder je Zeile.
- Ein Kopfblock am Anfang der Markdown-Datei (Pandoc-Stil, kleine
  YAML-Teilmenge in `src/kladde/front_matter.tl`) setzt Titel, Autor, Datum,
  Format, Layout und Literatur; die Kommandozeile hat Vorrang, Pfade gelten
  relativ zur Datei. Eine `.kladde`-Datei im Verzeichnis oder darüber setzt
  Voreinstellungen für ein Projekt. `\mdinput` überspringt den Kopfblock.
- `--bibliography DATEI.bib` (wiederholbar) bzw. `KLADDE_BIBLIOGRAPHY`: Das
  Literaturverzeichnis erscheint nur, wenn das Dokument zitiert;
  `--citation-style` wählt den biblatex-Stil. Eigene Templates nutzen
  `\ifKladdeHasBibliography`, `\KladdeBibliographySetup` und
  `\KladdeHasCitations`.
- Standard-Templates: ein Ordner mit `template.yaml` in
  `~/.config/kladde/templates` (oder `$KLADDE_TEMPLATES`); `template: NAME`
  oder `--template NAME` wählt ihn, `--templates` listet sie.
- Mehrere Varianten mit einem Aufruf: `format`/`audience` nehmen Listen;
  jede Kombination wird als eigenes PDF parallel gebaut. Watch beobachtet
  alle, Ctrl-C beendet alle.
- Formate `text`, `handout` und `slides` (Beamer) aus derselben Quelle,
  jeweils auch als Dozentenausgabe. Dazu Speaker-Notes, Schreibrand,
  `--slide-level`, `--h1 section|frame|hide|outline`.
- latexmk baut in einem dauerhaften Build-Verzeichnis je PDF unter
  `~/.cache/kladde/builds/` und nur bei geänderter Eingabe. `--watch` nutzt
  `latexmk -pvc`. Eine Sperre verhindert parallele Builds desselben PDFs;
  alte Build-Verzeichnisse werden aufgeräumt. Fehlgeschlagene Builds
  behalten das letzte PDF.
- Paketoptionen `profile=handout|slides`, `slide-level`, `audience`, `h1`,
  `code` und `subtitles` bieten dasselbe Vorlesungslayout auch für
  `\mdinput` in eigenen Projekten.
- Folienstruktur nach Pandoc-Beamer-Konventionen: Überschriften, `---` als
  Fortsetzungsfolie, `. . .` als Overlay.
- Fenced Divs steuern die Sichtbarkeit (`script`, `slides`, `instructor`,
  `student`, auch kombiniert) und Annotationen (`notes` mit Markdown und
  LaTeX, `footer`). Falsche Verschachtelung erzeugt Warnungen, fehlende
  oder überzählige Schlusszäune einen Abbruch mit Zeilennummer. Eine
  Folienüberschrift innerhalb einer Umgebung ist ein Fehler.
- `columns`/`column`-, `figure`- und `caption`-Divs für Spaltenlayout und
  Abbildungen; Bilder mit `{width=…}`/`{height=…}`.

### Generisches LaTeX-Mapping

Eine Regel für alles, wofür Markdown keine Syntax hat: **Eine Klasse nennt
ein LaTeX-Konstrukt.** Attribute in Pandoc-Syntax (`{#id .klasse key=wert}`)
liest `src/kladde/attributes.tl`; `LATEX-MAPPING.md` beschreibt die Regel
vollständig. Kurz:

- Klassen und Paare an einer Folienüberschrift sind Frame-Optionen,
  `#id` wird `label=id`.
- Divs sind Umgebungen; die Zaunzeile liest sich wie die `\begin`-Zeile.
- Spans sind Kommandos: `[Text]{.alert on=2-}` → `\alert<2->{Text}`.
- `on=` ist überall das Beamer-Overlay.
- Kladde entscheidet die Struktur, LaTeX das Aussehen: Wo Kladde ein
  Konstrukt mit eigenem Aussehen schreibt, schreibt es einen Hook
  (`KladdeTable`, `\KladdeRule`, `KladdeFigure`, `KladdeColumns`,
  `\KladdeNoteLabel` …), den `kladde.sty` vorbelegt.

### CommonMark

Alle 652 Beispiele der Spezifikation 0.31.2 (`tests/commonmark/spec.lua`,
CC-BY-SA 4.0) werden konvertiert und über eine gemeinsame Normalform mit dem
HTML der Spezifikation verglichen. `tests/commonmark/report.md` zeigt den
Stand je Abschnitt: Jedes nicht bestandene Beispiel ist eine begründete,
bewusste Abweichung, offen ist keines. Die Gründe (HTML, eingerückte
Codeblöcke, Setext mit `---`, TeX-Escapes, `@` nach Satzzeichen) nennt auch
manual/markdown.md unter „Differences from CommonMark“. `make test` schlägt fehl, wenn
ein bestandenes Beispiel zurückfällt oder eine Abweichung plötzlich besteht.
Nach Änderungen: `lua tests/commonmark/conformance.lua --update`.

### Paket

- Markdown-Dateien werden im LuaTeX-Recorder registriert;
  `\mdincludeonly` unterstützt selektive Includes.
- Der Ausgabe-Cache berücksichtigt Inhalt, Konfiguration und den
  Fingerabdruck des Bundles; Fragment und Source Map werden atomar
  geschrieben.
- Links setzen separat geladenes `hyperref` voraus.
- `make dist` baut ein TeX-Live-Archiv, `make overleaf-zip` ein
  Upload-Bundle.

## Verifikation

- `make test`: Unit- und Fixture-Tests, CommonMark-Konformität, die Beispiele
  und Fixtures in sechs Profilvarianten gegen die Golden-Snapshots in
  `tests/golden/` und ein kurzer Fuzzlauf.
- `make teal-check`: das Bundle stimmt mit den Teal-Quellen überein.
- `make coverage`: Zeilenabdeckung der Teal-Module aus Unit-, Golden- und
  kurzem Fuzzlauf, ohne zusätzliche Abhängigkeit; die CI schlägt unter
  99,5 % fehl. Annotierte Listings in `tests/tmp/coverage/`.
- `make coverage-cli`: dieselbe Messung für die CLI während ihrer
  Ende-zu-Ende-Suite (Grenze 98 %).
- `make latex-smoke`: LuaLaTeX-Läufe für aufgelöste Verweise, Zitationen
  mit biber, Recorder-/Ausgabeprüfungen und tatsächliche PDF-Linkziele.
- `make -j2 latex-lecture`: Handout, Folien und Annotationen als PDFs bauen
  und mit `pdfinfo`/`pdftotext` prüfen.
- `make cli-texlua` testet die CLI Ende-zu-Ende (parallel in Gruppen:
  Optionen, Varianten, Literatur, Templates, Watch, Sperren, Aufräumen,
  Abbruch). `make cli-dist-check` führt dieselben Tests mit der aus dem
  TeX-Live-Archiv installierten CLI aus.
- `make pdf-diff` vergleicht die PDFs eines Projekts seitenweise mit einer
  git-Revision; so werden Umbauten als pixelgleich abgenommen.
- GitLab CI führt diese Prüfungen bei Pushes und Merge Requests im
  TeX-Image aus, mit dem die Dokumente gebaut werden. Der wöchentliche geplante Lauf prüft zusätzlich 16.000
  Fuzz-Eingaben mit einem Seed aus dem UTC-Datum.

## Offene Arbeiten

- Container werden rekursiv gelesen statt über einen expliziten Stapel nach
  CommonMark. Ob Fortsetzungszeilen in tief verschachtelten Listen und
  Zitaten messbar Laufzeit kosten, ist noch nicht vermessen.
- Key-Value-Paare an Spans und Divs werden gelesen, aber nicht geschrieben;
  geplant ist, sie zum optionalen Argument zu machen
  (`[x]{.cmd k=v}` → `\cmd[k=v]{x}`).
- Normaler Text wird bewusst nicht vollständig für LaTeX escaped. Rohe
  LaTeX-Kommandos und Mathematik bleiben Teil des Schreibstils.
- Grenzfälle für Include-Pfade, große Dateien und Performance sind noch
  nicht systematisch abgesichert.
- Die Archive sind eine Grundlage für Distribution; eine CTAN-Veröffentlichung
  (Upload-Format, PDF-Handbuch, Ablage nach `tex/lualatex/`) steht noch aus.
- Die CLI hat keinen vorkompilierten Format-Cache; der erste Build eines
  PDFs ist dadurch langsamer.
- Ein weiterer Writer (z. B. Pandoc-JSON) könnte denselben AST nutzen; dafür
  sind der TeX-Cachekommentar und das abschließende `\par` in `core.convert`
  zu klären.

## Designentscheidungen

LaTeX-Funktionalität hat Vorrang vor strikter Markdown-Konformität. Unklare
Eingaben sollen möglichst erhalten bleiben und gezielt Warnungen liefern.
Caching soll konservativ bleiben. Ziel ist ein normal installierbares
LaTeX-Paket; LuaRocks ist kein zentrales Distributionsziel. Teal ist ein
reines Entwicklungswerkzeug, ausgeliefert wird generiertes Lua. Kladde kennt
keine Vorlagen oder Institutionen: Was LaTeX nicht kennt, definiert die
Vorlage. Die CLI ist ein Zusatz für Einzeldokumente; die direkte Einbindung
in LaTeX-Projekte bleibt ein Kernanwendungsfall, die Dissertation der
Kompatibilitätsmaßstab.
