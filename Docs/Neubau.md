# Entwicklungsbericht zu R4Craft 0.4.X

## Vergleich mit 0.3.29

Bis zum [Weltwechsel mit 0.4.44](Wechsel.md) liefen der bisherige Webclient und die Node-Dienste weiter. Parallel entstanden die drei Godot-Exporte und der Rust-Server. Die folgenden Messungen und Entscheidungen beziehen sich jeweils auf den genannten Entwicklungsstand. Für die aktuelle Bedienung gelten [Spielanleitung](Spielanleitung.md), [Entwicklungsbetrieb](Entwicklung.md) und [Betrieb](Betrieb.md). Die letzte vollständige Fassung vor dem Neubau ist in Git unter `7d34151` zu finden.

### Was den Wechsel überdauert

| Bereich | Verhalten beim einmaligen Wechsel |
| --- | --- |
| Konto | Konto-ID, Name und Passwortprüfwert zusammen übernehmen. Das bisherige Passwort gilt nach erneuter Anmeldung. Aktive Kontosperren bleiben bestehen. |
| Profil | Tasten, Empfindlichkeit, Sichtfeld, Skalierung, Sichtweite, Gras, Helligkeit, Auflösung, Hinweise, Bewegung, Blitze und Lautstärken erhalten. Gerätegrenzen dürfen diese Werte beim Laden nicht überschreiben. |
| Zugang | Das gemeinsame Zugangspasswort bleibt Dienstkonfiguration. Sitzungen, Freigaben und Einmalcodes verfallen. |
| Welt | Neuen Seed mit dem neuen Rust-Generator starten. Die bisherigen Generatoren, Bauten, gespeicherten Blockänderungen, Werkbänke, Aufträge, Pflanzen, Stapel und Kalenderdaten entfallen. |
| Figur | Am sicheren Einstieg mit vollen Lebens-, Atem- und Nahrungswerten, leerem Rucksack, leerer Ausrüstung, null Erfahrung und unerkundeter Karte beginnen. Ab dann beim Wiederbeitritt den neuen Stand verwenden. |

Die getrennte Rückfallkopie enthält die bisherige Anwendung und ihre ganze Datenablage. In die neue Installation gelangen nur die vorgesehenen Kontodaten. Die Vergleichslandschaft unten entsteht aus dem bisherigen Quellcode mit eigenen Daten. Sie gehört ausschließlich zum Entwicklungsbetrieb.

### Funktionsumfang für den Vergleich

| Bereich im bisherigen Spiel | Zu erhaltendes Verhalten | Referenz in Source/ |
| --- | --- | --- |
| Titel und Konto | Tag und Nacht, Ton, Zugang, Registrieren, Anmelden, Abmelden, Passwortwechsel und Rücksetzung, MOTD, Wartung, Welt betreten | client/app.ts, server/auth.ts |
| Welt | 20 Schritte/s, Input mit Sequenz und Zeit, Vorhersage, Kollision, Schwimmen und Uferausstieg, Sichtweite und priorisierte Bestätigungen | shared/move.ts, shared/motion.ts, server/game.ts |
| Überleben | Nahrung alle 15 Sekunden, Hunger bremst und stoppt Heilung, Atem und Fallschaden, Wiedereinstieg mit Gegenständen, separater bestätigter Charakter-Reset | server/game.ts, client/play.ts |
| Interaktion | Schlag und Abbruch, Abbauzeit, Werkzeuganforderung, Handsperre, Ziele durch Gras, Bauen und Wasser, Beute mit zehn Minuten Lebenszeit | shared/shapes.ts, server/chunks.ts, client/hands.ts |
| E, C und K | 45 Plätze, 1–9 und leere Hände auf 0, Stapel teilen, fünf Aufträge je Rucksack und Bank, neun Ausgaben, Drehen mit R, Holzfällen bis Level 1, vier Rüstungsteile | shared/items.ts, shared/crafting.ts, shared/equipment.ts |
| Wald | Totholz als Einstieg, Stamm und Stumpf, Bucheckern, aktive Wachstumszeit, Beeren mit Offline-Wachstum, Essen, Bruchsteine, Sammeln mit F | server/forest.ts, shared/berries.ts |
| M und Enter | Erkundung aus bestätigten Positionen im Radius 24, verschiebbare Karte mit Mitspielern, sichtbare Ausrüstung, Chat und Meldungen | server/atlas.ts, client/map.ts, client/figures.ts, client/chat.ts |
| Tab, Escape und F3 | Tastenbelegung und Optionen, Mausbindung, Fokusverlust, Diagnose von Bildzeiten, Netzwerk, Speicher und Serverlast | client/play.ts, client/cursor.ts, shared/preferences.ts |
| Atmosphäre | Berliner Mitternacht und Jahreszeit, Zeitversatz, Fronten, Wind und Niederschlag, abgestimmte Beleuchtung und Geräusche, Musikpausen | shared/world.ts, shared/climate.ts, client/scene.ts, client/music.ts |
| Verwaltung | Status, Startwunsch, Stopp, Speichern, Moderation, Wetter und Ortsprognose, Vorschau, Weltenwechsel, Sicherungen, Wiederherstellung, Protokoll und Katalog | server/admin.ts, server/main.ts, server/data.ts, ops/ |

## Isolierter Start und Messung

Nach `npm ci` und `npm run build` in `Source/` startet `node next/local.mjs` den bisherigen Server mit einer neuen lokalen Welt. Die Ausgabe nennt eine freie Loopback-Adresse und den Pfad zur nur lokal lesbaren Zugangsdaten-Datei. Strg+C beendet die Instanz. Jeder Start verwendet ein eigenes Verzeichnis unter `Temp/v04/` und einen eigenen Steuersocket.

Für die folgenden Befehle im Projektstamm müssen die Linux-Bibliotheken für Chromium und eine Systemschrift bereitstehen. Die Messung ist ein manuelles Entwicklungswerkzeug. Sie läuft außerhalb des normalen Builds und der Tests.

~~~bash
export PLAYWRIGHT_BROWSERS_PATH="$PWD/Temp/browsers"
npm install --prefix Temp --no-save playwright@1.66.0
Temp/node_modules/.bin/playwright install chromium
node Source/next/reference.mjs
node Source/next/measure.mjs
~~~

`Temp/v04/reference/route.json` enthält die fünf Kameras, Wetterfelder und die Vereinigung der benötigten 290 Chunks mit Objektgruppen. Dieselbe Datei dient dem Godot-Vergleich. Die Terrainwerte folgen der bisherigen Lauflängenkodierung in `shared/world.ts`. Die Kamera sitzt jeweils 1,6 Blöcke über dem angegebenen Fußpunkt. Die Winkel sind im Bogenmaß angegeben. Seed 13, Maßstab 1, Meeresspiegel 29, klarer Himmel, 14. Juli 2026 um 12 Uhr Berliner Zeit, Sichtfeld 73° und 1280 × 720 Bildpunkte bleiben gleich.

| Ort | X | Y | Z | Gierwinkel | Neigung |
| --- | ---: | ---: | ---: | ---: | ---: |
| Einstieg | 35,5 | 46 | 46,5 | −0,30 | −0,16 |
| Flussufer | 48,5 | 36 | 8,5 | −0,65 | −0,29 |
| Fernblick | 80,5 | 56 | 100,5 | 0,60 | −0,28 |
| Wald | −21,5 | 40 | 100,5 | −0,30 | −0,15 |
| Höhle | 37,5 | 24 | 44,5 | 0 | −0,10 |

`measure.json` trennt den lokalen Beitritt mit regulärer Anmeldung von den festen Ansichten. Der Beitritt misst vom Auslösen des Starts bis zur Bereitschaftsmeldung des Clients. Die Nutzdaten zählen die eingehenden WebSocket-Nachrichten vor Kompression bis fünf Sekunden danach. Der Server meldet Stichproben der Schrittdauer. Die Kameras laden jeweils die vorbereiteten Chunks, warten auf den Meshaufbau, zeichnen zehn Aufwärmbilder und messen 25 Bildintervalle ohne HUD. Die Speicherwerte beschreiben die entpackten Blockfelder und eine Schätzung des JS-Heaps. Sie erfassen weder den gesamten Prozess noch den Grafikspeicher.

## Vergleichswerte aus 0.3.29

Chromium 160.0.8195.19 lief unter Linux mit SwiftShader auf sechs virtuellen CPU-Kernen. Die Werte zeigen die Last bei Software-Rendering. Für einen PC mit Grafikkarte sind eigene Messungen nötig. Bei Radius 2 begrenzt der alte Client die interne Auflösung auf 1088 × 612, bei 4 und 6 auf diesem Gerät auf 1280 × 720.

Der Einstieg dauerte 2484 ms. Innerhalb von 7484 ms kamen 69 Chunks und insgesamt 372586 Byte an Nutzdaten vom Server an. Bei 65 Stichproben lag die Schrittdauer im Mittel bei 0,7 ms und höchstens bei 5,6 ms.

| Radius | Kamera | Aufbau in ms | Median in ms | P95 in ms | Blockfelder in MiB | JS-Heap in MiB | Zeichenaufrufe |
| ---: | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 2 | Einstieg | 213 | 150,0 | 183,4 | 1,0 | 45,2 | 34 |
| 2 | Flussufer | 187 | 116,6 | 150,0 | 1,0 | 42,6 | 38 |
| 2 | Fernblick | 230 | 133,3 | 150,0 | 1,0 | 45,2 | 19 |
| 2 | Wald | 199 | 150,0 | 200,0 | 1,0 | 61,0 | 34 |
| 2 | Höhle | 226 | 83,4 | 100,1 | 1,0 | 42,6 | 22 |
| 4 | Einstieg | 525 | 349,9 | 383,4 | 3,2 | 68,9 | 78 |
| 4 | Flussufer | 407 | 250,1 | 300,0 | 3,2 | 73,1 | 76 |
| 4 | Fernblick | 429 | 283,4 | 349,9 | 3,2 | 64,8 | 49 |
| 4 | Wald | 443 | 333,4 | 383,3 | 3,2 | 68,9 | 68 |
| 4 | Höhle | 403 | 150,0 | 183,3 | 3,2 | 64,8 | 73 |
| 6 | Einstieg | 627 | 333,3 | 366,7 | 6,4 | 110,6 | 139 |
| 6 | Flussufer | 536 | 266,7 | 299,9 | 6,4 | 110,6 | 118 |
| 6 | Fernblick | 586 | 266,7 | 333,3 | 6,4 | 110,6 | 107 |
| 6 | Wald | 531 | 333,3 | 383,4 | 6,4 | 92,9 | 126 |
| 6 | Höhle | 691 | 183,3 | 200,1 | 6,4 | 110,6 | 130 |

## Drei Godot-Exporte ab 0.4.2

Alle drei Pakete verwenden dasselbe Projekt in `Source/godot/`. Die gemeinsame Szene in `main.tscn` zeigt den Titel auch ohne Server. Die erste Offline-Wiese aus 0.4.2 wurde in 0.4.11 durch die reguläre Anmeldung und den Einstieg in die aktive Welt ersetzt.

Verwendet wird [Godot 4.8 stable](https://github.com/godotengine/godot/releases/tag/4.8-stable) in der Standardausgabe mit GDScript und dem Compatibility-Renderer. Der Linux-Buildhost braucht Python ab 3.11 und curl. Für den Windows-Export kommt der C-Compiler von MinGW-w64 hinzu. `MINGW_CC` überschreibt den Namen `x86_64-w64-mingw32-gcc`. Die folgenden Befehle im Projektstamm laden den offiziellen Editor und das Vorlagenarchiv mit SHA-256-Prüfung in `Temp/v04/`. Ein System mit einer passenden Godot-Installation kann den ersten Befehl und die beiden Variablen weglassen.

~~~bash
python3 Source/next/godot_tools.py
HOME="$PWD/Temp/v04/home" GODOT="$PWD/Temp/v04/tools/godot" python3 Source/next/export.py
~~~

`export.py` akzeptiert auch einzelne Ziele wie `Web`, `Linux` und `Windows`. Es kopiert das Projekt in ein temporäres Verzeichnis, setzt dort die Spielversion aus `Source/VERSION`, importiert die Ressourcen und baut mit `--headless --export-release`. Im Editor liest das Projekt die Versionsdatei direkt. Die drei Profile schließen nur die Startszene und ihre benötigten Ressourcen ein. Ausgabepfade unter `Temp/v04/build/` enthalten pro Ziel das vollständige Paket.

| Ziel | Einstieg | Darstellung |
| --- | --- | --- |
| Web | `web/index.html` | WebGL 2 und WebAssembly, zunächst ohne Threads |
| Linux x86_64 | `linux/R4Craft.x86_64` | OpenGL |
| Windows x86_64 | `windows/R4Craft.exe` | OpenGL |

Das gesamte Webverzeichnis über den lokalen HTTPS-Testhost bereitstellen. Auf dem Desktop müssen die ausführbare Datei und die gleichnamige PCK-Datei im selben Ordner bleiben. Zu Windows gehört außerdem `R4Vault.exe`. Die visuelle Prüfung erfordert ein Fenster oder einen virtuellen Bildschirm.

### Windows-Paket unter Wine

Das Windows-Paket wird dauerhaft mit Wine auf Linux geprüft. Die unmodifizierte x86_64-EXE läuft mit der PCK-Datei aus dem Export. Sie verwendet denselben Gamecode wie das Web- und Linux-Paket. Wine bildet die Windows-Schnittstellen nach. Aussagen zu tatsächlichen Windows-Treibern, Signaturdialogen und Systemdiensten lassen sich daraus nur eingeschränkt ableiten.

Beispiel für eine lokale Wine-Installation mit x86_64-Unterstützung, grafischer Sitzung und OpenGL ab 3.3. Das Präfix unter `Temp/` bleibt von persönlichen Anwendungen getrennt.

~~~bash
export WINEPREFIX="$PWD/Temp/v04/wine-r4craft"
wine Temp/v04/build/windows/R4Craft.exe
~~~

Auf einem Host ohne Desktop stellt Xvfb ein Bild bereit. Beispiele für die Sichtprüfung mit Software-OpenGL und vier gerenderten Bildern pro Desktop-Paket folgen unten. Der Dummy-Audiotreiber gilt nur für diese stummen Aufnahmen.

~~~bash
export LIBGL_ALWAYS_SOFTWARE=1
cd Temp/v04
xvfb-run -a -s '-screen 0 1280x720x24' build/linux/R4Craft.x86_64 --audio-driver Dummy --write-movie linux.png --quit-after 4
xvfb-run -a -s '-screen 0 1280x720x24' wine build/windows/R4Craft.exe --audio-driver Dummy --write-movie windows.png --quit-after 4
~~~

Unter Wine 10 kann Godot beim Erstellen der Windows-Dispatcherwarteschlange den Fehler `0x80004001` melden. Beim ersten Durchlauf erschienen trotzdem Szene, deutsche Beschriftung und Version. Die Bilder und das Startprotokoll gehören zur Beurteilung.

## Gemeinsame Definitionen ab 0.4.3

Die [Protokollbeschreibung](Protokoll.md) führt Beitritt, Datentypen und Zuständigkeiten auf. Der Rust-Kern in `Source/rust/` verwendet Rust 1.100.1, Edition 2024 und eine feste Cargo.lock. Mit einem Linux-C-Linker und Rustup im Projektstamm bauen.

~~~bash
export CARGO_TARGET_DIR="$PWD/Temp/v04/target"
cd Source/rust
cargo build --locked
~~~

`Source/contracts/` enthält die neuen, sprachunabhängigen Daten. Beim Umstieg stimmen alle 27 Gegenstände und zehn Rezepte einschließlich Zeitumrechnung mit 0.3.29 überein. Außerhalb der zehn Blöcke bleiben die Nummern 8–16 und 19–79 reserviert. Die Nummern 80–96 gehören den vorhandenen Ressourcen, Werkzeugen, Stationen und Ausrüstungsteilen.

## Geländeaufbau ab 0.4.4

Die Messszene wird nur mit `--reference` exportiert. Sie liest die vorbereitete Landschaft aus dem Paket. Nach dem Erzeugen von `route.json` im Projektstamm ausführen.

~~~bash
python3 Source/next/export.py --reference Web Linux
node Source/next/compare.mjs
node Source/next/measure.mjs --stream
~~~

`compare.mjs` startet einen lokalen HTTP-Server und schreibt `Temp/v04/reference/reference-chromium.json`. Die erste Spalte mit Zeiten misst vom Szenenbeginn bis zu neun fertigen Chunks um die Kamera. Dort bewegt sie sich um 0,05 Blöcke. Der vollständige Aufbau umfasst 21, 69 oder 137 Chunks und die gleichzeitig gezeichneten Bilder. Die Spitze bezeichnet das längste Bildintervall während des Ladens. Median und P95 folgen nach dem Aufbau, wie oben mit 10 Aufwärmbildern und 25 Messwerten. Alle Zeiten sind Millisekunden.

Auf demselben Linux-Host mit Chromium 160.0.8195.19 und SwiftShader brauchte der Webexport ohne Threads einschließlich Download und Start bis zur ersten Kamerabewegung 2712 ms. Der Spitzenwert eines Chromium-Rendererprozesses (VmHWM, einschließlich WebAssembly, ohne separaten GPU-Prozess) lag bei 376,6 MiB. Der größte gemeldete Wert für Godots Renderpuffer betrug 27,8 MiB. Ein Byte je Block halbiert die reinen Blockdaten gegenüber 0.3.29.

| Radius | Kamera | Erste Bewegung | Aufbau | Spitze | Median | P95 | Blockfelder in MiB | Zeichenaufrufe |
| ---: | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 2 | Einstieg | 1888 | 2687 | 635,5 | 98,6 | 113,0 | 0,5 | 24 |
| 2 | Flussufer | 1306 | 2132 | 193,7 | 147,6 | 155,3 | 0,5 | 28 |
| 2 | Fernblick | 919 | 1724 | 148,5 | 86,1 | 92,5 | 0,5 | 21 |
| 2 | Wald | 734 | 1452 | 151,1 | 101,6 | 116,7 | 0,5 | 20 |
| 2 | Höhle | 1250 | 2076 | 177,6 | 147,7 | 173,4 | 0,5 | 18 |
| 4 | Einstieg | 1007 | 8067 | 262,0 | 226,4 | 260,3 | 1,6 | 66 |
| 4 | Flussufer | 1032 | 10257 | 329,7 | 297,7 | 306,7 | 1,6 | 64 |
| 4 | Fernblick | 934 | 7184 | 233,0 | 204,1 | 214,2 | 1,6 | 48 |
| 4 | Wald | 706 | 7276 | 269,6 | 232,0 | 257,6 | 1,6 | 55 |
| 4 | Höhle | 1069 | 10956 | 348,1 | 292,1 | 308,7 | 1,6 | 58 |
| 6 | Einstieg | 1046 | 18216 | 330,6 | 295,4 | 324,2 | 3,2 | 117 |
| 6 | Flussufer | 1284 | 23484 | 395,7 | 361,8 | 381,4 | 3,2 | 110 |
| 6 | Fernblick | 989 | 17070 | 323,2 | 289,0 | 323,0 | 3,2 | 95 |
| 6 | Wald | 799 | 20743 | 411,6 | 299,8 | 325,9 | 3,2 | 103 |
| 6 | Höhle | 1223 | 26076 | 430,3 | 368,7 | 381,6 | 3,2 | 108 |

Der Modus `--stream` wiederholt den Einstieg mit dem bisherigen Three.js-Client und zeichnet bereits während des Aufbaus. Er verwendet dieselbe Neunergruppe zur Freigabe der Kamera. Die Werte oben für 0.3.29 bei ruhendem Bild bleiben davon getrennt. Der damalige Beitritt über den Server enthielt zusätzlich den Netzverkehr. Die Godot-Kamera arbeitet hier noch lokal.

| Radius | Erste Bewegung alt / Godot | Vollständig alt / Godot | Spitze alt / Godot | Renderer alt in MiB |
| ---: | ---: | ---: | ---: | ---: |
| 2 | 1394 / 1888 | 1989 / 2687 | 225,4 / 635,5 | 281,8 |
| 4 | 2457 / 1007 | 10444 / 8067 | 362,4 / 262,0 | 364,1 |
| 6 | 2272 / 1046 | 21079 / 18216 | 437,5 / 330,6 | 444,7 |

Die erste Godot-Ansicht enthält einmalige Startkosten. Die folgenden Ansichten verwenden dieselbe Instanz, der alte Client erzeugt je Ansicht einen neuen Tab. Der alte Renderer zeigt schon detailliertere Vegetation, Himmel und Wetter und blendet in Höhlen entfernte Flächen aus. Der neue verwendet einfache Instanzen und getrennte Oberflächen für Land und Wasser. Insbesondere Höhlen, Ufer und der vollständige Aufbau großer Sichtweiten bleiben auf diesem Gerät teuer. Die Messung erlaubt noch keine Empfehlung für die maximale Sichtweite auf einem PC mit Grafikkarte.

`world/terrain.gd` hält je Chunk eine unveränderliche Kopie der Blockdaten und eine laufende Revision. Ein Job liest die vier Nachbarn, verarbeitet schichtweise und bündelt sichtbare Flächen mit gleicher Richtung, Höhe und Farbe. Die Hauptschleife übergibt höchstens vier fertige Chunks je Bild. Änderungen am Rand aktualisieren beide Seiten. Auch beim Entladen verwirft der Client überholte Ergebnisse. Ein zusätzlicher Test nach dem Messlauf prüfte den schmalen Wasserstreifen zwischen unterschiedlich hohen Wassersäulen an einer Chunkgrenze.

## Webauslieferung und Threads ab 0.4.5

Die [Godot-Webausgabe](https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_web.html) läuft über HTTPS. Die lokale Konfiguration `Source/next/Caddyfile` verwendet ausschließlich Loopback, legt ihre eigene Zertifizierungsstelle an und installiert sie nicht im Betriebssystem. Der lokale Testbrowser akzeptiert das Testzertifikat nur in seinem separaten Kontext. Für die Spielpakete die Variable `R4_WEB` weglassen. Für die Messung im Projektstamm mit angelegter Referenz und installiertem Playwright ausführen.

~~~bash
python3 Source/next/export.py --reference --threads Web
export XDG_DATA_HOME="$PWD/Temp/v04/caddy/data"
export XDG_CONFIG_HOME="$PWD/Temp/v04/caddy/config"
export R4_WEB="$PWD/Temp/v04/build/reference/web"
caddy run --config Source/next/Caddyfile --adapter caddyfile
~~~

In einem zweiten Terminal mit denselben Browserpfaden messen. Firefox braucht einen Bildschirm, zum Beispiel Xvfb. Ohne den URL-Parameter läuft die gesamte Reihe mit allen drei Sichtweiten.

~~~bash
for browser in chromium firefox
do
  node Source/next/compare.mjs "$browser" single-2 'https://127.0.0.1:18444/?radius=2'
  node Source/next/compare.mjs "$browser" parallel-2 'https://127.0.0.1:18443/?radius=2'
done
~~~

Beide Adressen liefern denselben Ordner. Port 18443 setzt COOP auf `same-origin` und COEP auf `require-corp`. Auf 18444 fehlen die beiden Header absichtlich. Beide Ports bleiben lokal. Caddy liefert WASM als `application/wasm`, PCK als `application/octet-stream` und Skripte als `text/javascript` mit Zstandard oder gzip. Die CSP erlaubt Skripte vom eigenen Ursprung und die Ausführung von WebAssembly. Bilder, Worker und Ton können lokal erzeugte Blob-URLs verwenden. Alle heruntergeladenen Ressourcen kommen vom eigenen Ursprung. Die Startseite lädt Manrope mit beiliegender OFL-Lizenz, das Spiel seine mitgelieferte Schrift und lokale Audiodaten.

`--threads` erzeugt zusätzlich das parallele Webprogramm. Der Export vergleicht beide PCK-Dateien byteweise und legt nur eine ab. Vor dem Download von Engine und Spieldaten prüft die Startseite zuerst WebGL 2 und WebAssembly. Bei fehlender Unterstützung zeigt sie die Desktop-Downloads an. Für parallelen Aufbau sind zusätzlich ein isolierter Tab, ein Worker und gemeinsamer WebAssembly-Speicher nötig. Andernfalls lädt direkt die Ausgabe ohne Threads. Beide Ausgaben verwenden dieselbe Szene und dieselben Materialien. Zwei [Godot-Worker](https://docs.godotengine.org/en/stable/classes/class_workerthreadpool.html) können Geometrie aus unveränderlichen Blockdaten berechnen. Nur der Hauptthread erstellt die Renderobjekte.

### Fünf Ansichten mit Radius 2

Linux mit sechs virtuellen Kernen, 1280 × 720, intern 85 Prozent. Chromium verwendet SwiftShader und Firefox llvmpipe. Die Spalte Start misst ab Navigation inklusive HTTPS-Download bis zur ersten Bewegung. Aufbau, längstes Ladebild, Bildmedian und P95 sind jeweils die Mediane der fünf Kamerawerte in Millisekunden. Der Speicher ist der größte gemessene Höchststand eines einzelnen Inhaltsprozesses in MiB. Browser und Grafiktreiber getrennt vergleichen.

| Browser | Threads | Start | Aufbau | Längstes Ladebild | Bildmedian | P95 | Speicher |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Chromium 160 | aus | 3294 | 2152 | 173,5 | 100,6 | 108,0 | 385,8 |
| Chromium 160 | an | 3370 | 1713 | 152,8 | 100,1 | 111,8 | 414,8 |
| Firefox 162 | aus | 2284 | 1418 | 208,0 | 22,0 | 25,0 | 409,5 |
| Firefox 162 | an | 2531 | 791 | 166,5 | 22,2 | 25,3 | 500,2 |

**Standard ist vorerst der Webexport ohne Threads.** Der parallele Aufbau verkürzt die vollständige Ladephase dieser Route um rund 20 bzw. 44 Prozent. Er kostet dabei rund 29 bzw. 91 MiB zusätzlich, der Start dauert länger und die Bildzeiten nach dem Aufbau bleiben nahezu gleich. Mit der späteren laufenden Welt und echten Grafikkarten lohnt sich ein erneuter Vergleich. Die Desktop-Pakete können bereits parallel arbeiten.

Wenn das Fenster den Fokus verliert, gibt das Spiel die Bewegungstasten und die Maus frei. Beim Wechsel zurück erhält das sichtbare Spielfeld wieder den Fokus. Godot passt die Zeichenfläche an die aktuelle Fenstergröße an. Nach Verlust des WebGL-Kontexts bietet die Startseite ein bewusstes Neuladen an.

## Spielserver ab 0.4.6

Der Rust-Workspace baut ein eigenständig startbares Linux-Programm. Zum Kompilieren im Projektstamm sind Cargo mit der in `rust-toolchain.toml` angegebenen Toolchain und ein C-Linker erforderlich. Das fertige Programm benötigt auf dem Linux-Buildhost nur die Systembibliotheken libc, libm und libgcc_s.

~~~bash
export CARGO_TARGET_DIR="$PWD/Temp/v04/target"
(cd Source/rust && cargo build --release --locked)
export R4_BIND=127.0.0.1:18471
export GAME_ORIGIN=https://127.0.0.1:18444
export R4_DATA="$(mktemp -d "$PWD/Temp/v04/server-XXXXXXXX")"
"$CARGO_TARGET_DIR/release/r4craft-server"
~~~

Der Caddy-Aufbau oben reicht `/api/*` und `/play` an `127.0.0.1:18471` weiter. Bei anderer interner Adresse die Umgebungsvariable `R4_SERVER` vor dem lokalen Caddy-Start setzen. Für den isolierten Tab statt 18444 den Ursprung mit 18443 wählen. Die Desktop-Anwendungen senden Verbindungen an denselben HTTPS-Host. `R4_BIND` ist auf Loopback beschränkt, der Vorgabewert für den späteren Dienst ist `127.0.0.1:4071`. Es ist keine öffentliche Freigabe von 4071 nötig.

`GET /api/status` liefert Version, Protokoll, Welt, Wartungszustand, Zahl der Spieler und Verbindungen, Abbrüche sowie Laufzeiten in Mikrosekunden. Bei fehlender Welt bleibt der Status verfügbar. Der Speicherzugriff sperrt das gewählte Verzeichnis bis zum Prozessende. Der Server legt beim normalen Start keine Ersatzwelt an.

Die Simulation arbeitet mit einer monotonen Uhr in Schritten zu 50 ms auf einem eigenen Thread. Bei langer Unterbrechung begrenzt sie die nachzuholende Zeit auf 600 ms und zählt übersprungene Schritte. Dateizugriffe beim Start, JSON-Kodierung und Netzverkehr liegen außerhalb des Ticks. WebSocket erlaubt 64 gleichzeitige Verbindungen, je 64 wartende Eingaben, 16 geordnete Antworten und einen ersetzbaren Bewegungsstand. Fristen gelten für den Beitritt (8 Sekunden), das Senden (4 Sekunden) und ausbleibende Client-Nachrichten (30 Sekunden). Bei Stau wird die Verbindung beendet.

Die Linux-Signale verarbeitet ausschließlich `service.rs`. SIGUSR1 aktiviert die Wartung, SIGUSR2 hebt sie wieder auf. SIGTERM und Strg+C beenden den Dienst geordnet. Während der Wartung nimmt der Dienst keine neuen Spieler auf. Die lokale Prüfung umfasst einen Beitritt per WSS über Caddy, einen Versionskonflikt, eine Unterbrechung der Uhr und den Abbruch mit offenem Socket.

## Gemeinsame Referenzpartie ab 0.4.7

Die Beispielwelt enthält 21 Chunks der vorhandenen Messroute um die Einstiegskamera. Eine Figur kann über freie, gleich hohe Blöcke gehen, mit der rechten Maustaste Lehm auf den Boden setzen und ihn mit der linken wieder entfernen. Der erste Klick fängt die Maus ein. In 0.4.7 hatte der Prototyp noch keine vertikale Bewegung, reguläre Gegenstandskosten oder dauerhafte Spielstände. Seit 0.4.17 erhält jede Testfigur einen Lehmblock und verbraucht ihn beim Bau. In der regulären neuen Welt startet die Figur mit leeren Taschen. Die Testkonten existieren ausschließlich in der lokalen Ablage. Das reguläre Serverprogramm ohne das Feature `reference` lehnt den Testmodus ab.

Mit fertiger Referenzlandschaft, Godot-Vorlagen und Rust im Projektstamm ausführen. Die folgenden Befehle verwenden dieselben Verzeichnisse wie oben. Bei laufendem Testserver die Testkonten nicht neu erzeugen.

~~~bash
python3 Source/next/party.py
python3 Source/next/export.py --party
export CARGO_TARGET_DIR="$PWD/Temp/v04/target"
(cd Source/rust && cargo build --release --locked --features reference)
export R4_REFERENCE="$PWD/Temp/v04/party"
export R4_DATA="$(mktemp -d "$PWD/Temp/v04/server-XXXXXXXX")"
export R4_BIND=127.0.0.1:18471
export GAME_ORIGIN=https://127.0.0.1:18444
"$CARGO_TARGET_DIR/release/r4craft-server"
~~~

Lokalen Caddy wie oben mit `R4_WEB="$PWD/Temp/v04/build/party/web"` starten. Einmal das öffentliche Testzertifikat in den lokalen Testordner kopieren. Für den gemeinsamen Lauf der drei Programme einen Bildschirm, OpenGL und die Playwright-Installation aus dem Vergleich verwenden.

~~~bash
base="$PWD/Temp/v04"
cp "$base/caddy/data/caddy/pki/authorities/local/root.crt" "$base/party/"
export WINEPREFIX="$base/wine-r4craft"
"$base/build/party/linux/R4Craft.x86_64" -- --folder="$base/party" --exercise &
wine "$base/build/party/windows/R4Craft.exe" -- --folder="Z:$base/party" --exercise &
node Source/next/party.mjs
~~~

Ohne `--exercise` lassen sich die Desktop-Figuren manuell steuern. Die Übung erwartet einen frischen Server. Sie bewegt jede Figur über denselben Eingabeweg, zielt von ihrer bestätigten Position auf den Boden und fordert je einen Block an. Linux trennt die Verbindung und tritt nach 3,5 Sekunden wieder bei. Die Bilder unter `Temp/v04/party/` entstehen, sobald wieder drei Figuren anwesend sind und alle drei bestätigten Lehmblöcke gerendert wurden. Die Desktop-Pakete anschließend schließen.

### Ergebnis der gemeinsamen Partie in 0.4.7

Am 13. Dezember 2026 liefen alle drei Release-Exporte gleichzeitig auf dem Linux-Host mit Softwaregrafik. Die Zeiten beginnen beim Öffnen der WSS-Verbindung im Spiel und enden mit dem ersten Bewegungsstand. Die Bytezahl summiert empfangene JSON-Pakete bis dahin. Der Start der Anwendung, die Wine-Initialisierung und der Download der Web-Engine sind darin nicht enthalten.

| Client | Anzeige | Beitritt in ms | Empfangene Byte |
| --- | --- | ---: | ---: |
| Linux | Xvfb und llvmpipe, 960 × 540 | 1125 | 98825 |
| Windows | Wine 10, Xvfb und llvmpipe, 960 × 540 | 2270 | 98975 |
| Web | Chromium 160 und SwiftShader, 1280 × 720 | 12719 | 99158 |
| Linux beim Wiederbeitritt | gleiche Anzeige | 1884 | 99163 |

Jede Figur bewegte sich von Z 46,5 auf 46,035. In Chunk (2, 2) erreichten alle drei Clients nacheinander Revision 2, 3 und 4. Nach dem Wiederbeitritt meldeten sie drei anwesende Spieler und Revision 4. Die Bilder zeigen die zusammenhängende Lehmreihe von X 34 bis 36 auf Y 46 und Z 43 jeweils aus der eigenen Perspektive. Im ersten Versuch hatte eine Figur durch eine kürzere bestätigte Bewegung auf eine benachbarte Zelle gezielt. Der gemeinsame Lauf richtet den Blick jetzt von der bestätigten Position auf das Ziel.

Bis zum Wiederbeitritt gab es keine ausgelassenen Server-Schritte und keinen gemeldeten Sendestau. Der längste Schritt dauerte 7,744 ms. Der Browser trat als letzter bei und teilte sich die sechs Kerne mit beiden Desktop-Renderern. Seine 14,12 Sekunden ab Navigation zeigen die hohe Last dieser Konstellation. Der Webclient bleibt beim gemessenen Standard ohne Threads aus 0.4.5. Für die spätere Optimierung sind eigene Messungen auf einem Rechner mit Grafikkarte nötig.

## Konten und Weltstand ab 0.4.8

Der Server und seine Offline-Befehle verwenden denselben exklusiven Verzeichniszugriff. Für Entwicklung und Proben immer ein eigenes `R4_DATA` unter `Temp/` verwenden. Die 0.4-Ablage enthält `server.sqlite`, `worlds/<UUID>.sqlite` und `backups/`. Die Datenbanken haben getrennte Anwendungskennungen und eigene Formatnummern. Der Server prüft beide vor dem Schreiben. Eine fehlende aktive Welt erscheint im Status als `null`.

`import-v3` erwartet eine abgeschlossene SQLite-Sicherung des Kontoformats 3. Die Quelldatei wird ausschließlich lesend geöffnet. Ein noch gefülltes Journal neben der Sicherung erfordert zuerst eine vollständige Sicherung mit dem bisherigen Dienst. Der Import übernimmt Konto-ID, Name, Argon2id-Prüfwert, gespeicherte Einstellungen und noch aktive Sperren. Das Feld `created` der neuen Zeile erhält den Zeitpunkt der ersten Übernahme. Bei einer Wiederholung bleibt dieser Wert erhalten. Er ignoriert die frühere Weltdatenbank, den alten Weltverweis, Freigaben, Sitzungen und Einmalcodes. Das gemeinsame Zugangspasswort bleibt eine getrennte Dienstdatei.

Identische Einträge werden beim Wiederholen übersprungen. Namens- und ID-Konflikte, abweichende Einstellungen oder Prüfdaten brechen die ganze Transaktion ab. Der Import erfolgt bei gestopptem Rust-Dienst. Beispiel für eine eigene lokale Sicherung und einen neuen Ordner nach dem Build.

~~~bash
export R4_DATA="$(mktemp -d "$PWD/Temp/v04/probe-XXXXXXXX")"
server="$CARGO_TARGET_DIR/release/r4craft-server"
"$server" import-v3 "$PWD/Temp/v04/probe-konten.sqlite"
"$server" backup
~~~

`world-info` zeigt die aktive Welt. `character <Konto-ID>` durchläuft die Erstanlage einer Figur für ein bestehendes Konto in der aktiven Welt oder liest den bereits vorhandenen Stand. Der Vorgang speichert beim ersten Mal die Startposition, 100 Lebens-, Atem- und Nahrungspunkte, 45 leere Plätze, vier leere Ausrüstungsplätze, keine Aufträge und null Erfahrung. Die Erkundungstabelle bleibt leer. Die Welt hält ihre eigenen Erzeugungsparameter, einen zunächst ungesetzten Kalenderanker, einzelne Blockänderungen und Objektzustände. Beim Entfernen eines generierten Objekts markiert ein leerer Zustand dessen Verschwinden.

Die Probe mit zwei eigens erzeugten Konten bestätigte den unveränderten Inhalt der Quelldatei, den wiederholbaren Import und das vollständige Zurückrollen eines Konflikts. In der neuen Welt blieben geänderte Lebenspunkte beim zweiten Einstieg und nach dem Lesen der Sicherung erhalten. Bei einer fehlenden Weltdatei entstand keine Ersatzwelt.

## Neue Landschaft ab 0.4.9

Der Rust-Generator 1 verwendet 16 × 16 × 96 Blöcke je Chunk. Positive und negative Positionen werden in Weltkoordinaten ausgewertet. Für jeden Punkt berechnet `Generator::column` dieselbe Oberfläche für Gelände, Karte und spätere Vorschau. Die Flussmitten schwingen entlang der Täler, flache Ufer gehen in Auen und Hügel über. Seen entstehen in überschwemmten Senken. Hanglage, Höhe und Feuchtigkeit beeinflussen Boden, Temperatur und Bewuchs. Über tiefen Gängen bleibt ein geschlossenes Dach. Höhere Galerien führen an freiliegenden Felswänden ins Freie.

Eine Vorschau nennt bis zu vier geeignete Startflächen je Seed. Die Mitte und ihre acht Nachbarn müssen trocken, gleich hoch und frei sein. Die Suche prüft Wege von höchstens 24 Schritten zu Totholz, Beeren und einem begehbaren Ufer. Die Stufen dürfen auf diesem Weg jeweils höchstens einen Block hoch sein. `world-new` erstellt eine neue Welt und aktiviert ihre eigene Kennung. Der vorherige Weltstand bleibt separat. Keine alten Generatoren sind erforderlich. Die folgenden Beispiele beziehen sich auf einen leeren lokalen Ordner.

~~~bash
export R4_DATA="$(mktemp -d "$PWD/Temp/v04/landschaft-XXXXXXXX")"
server="$CARGO_TARGET_DIR/release/r4craft-server"
"$server" preview 1 29 13 786 9865 -1703 94
"$server" world-new Flusstal 13 1 29
"$server" world-info
~~~

Die Zahlen nach dem Namen sind Seed, Maßstab (0,7 bis 2) und Meeresspiegel (21 bis 36). Optional folgen die ganzzahligen X- und Z-Koordinaten einer geprüften Startfläche. Die Mitte eines Blocks liegt jeweils bei der Koordinate plus 0,5. Bei Maßstab 1 und Meeresspiegel 29 ergaben sich diese ersten Vorschläge.

| Seed | Fußpunkt X / Y / Z | Totholz X / Z | Beeren X / Z | Wasser X / Z |
| ---: | --- | --- | --- | --- |
| 13 | 6,5 / 34 / 0,5 | 7 / −2 | 13 / −9 | 19 / 0 |
| 786 | 64,5 / 32 / 0,5 | 58 / −2 | 64 / 4 | 53 / 0 |
| 9865 | 47,5 / 32 / 36,5 | 54 / 36 | 47 / 31 | 36 / 36 |
| −1703 | 67,5 / 31 / 0,5 | 66 / 3 | 69 / 3 | 59 / 0 |
| 94 | 65,5 / 32 / 0,5 | 65 / −2 | 66 / −6 | 58 / 0 |

Beim Laden legt Rust einzelne Block- und Objektänderungen über die erzeugten Daten. Ein Eintrag für Luft erhält den Abbau. Erst das Entfernen der Änderung stellt den natürlichen Zustand her. Eine unbekannte Generatorversion verhindert das Laden.

In 1.681 Chunks mit Seed 13 wurden 430.336 Spalten geprüft. An 349 Stellen lagen mindestens zwei übereinanderliegende Luftblöcke seitlich zum offenen Gelände. Mehrere solcher Stellen können zum selben Höhleneingang gehören. Der Fluss blieb im geprüften Ausschnitt über 513 Reihen bei Maßstab 0,7, 1 und 2 verbunden. Acht Chunks wurden in umgekehrter Reihenfolge parallel erzeugt und einschließlich Objekten verglichen. Weitere 384 Einstiege verteilten sich auf 64 Seeds und drei Kombinationen aus Maßstab und Meeresspiegel.

## Konten auf dem Testserver

`GAME_ORIGIN=https://127.0.0.1:18444` muss exakt zum Test-Caddy passen. Bei `TRUST_LOCAL_PROXY=1` liefert dieser die Verbindungsadresse über das von ihm überschriebene Feld `X-Real-IP`. Rust bindet ausschließlich an Loopback. Das Zugangspasswort für den lokalen Versuch über die Standardeingabe an `r4craft-server access` übergeben. Der Prüfwert liegt in `R4_DATA/access.argon2` oder in der durch `PASS_FILE` festgelegten Datei. Drei Fehlversuche sperren den Zugang für eine Stunde. Die aufwendige Passwortprüfung läuft außerhalb der Simulation.

Der Server muss für die folgenden Kontobefehle beendet sein. `reset NAME` gibt einen einmal gültigen Code aus, der nach zehn Minuten verfällt. Den Code vertraulich an die betroffene Person weitergeben. `logout NAME` beendet die Sitzung. `ban NAME STUNDEN GRUND` sperrt das Konto und beendet die Sitzung. `unban NAME` hebt die Sperre auf.

Geprüft mit künstlichen Altdaten, eigenem Zugang und neuer Welt unter Temp. Chromium konnte sich mit dem alten Argon2id-Prüfwert anmelden und die bisherigen Einstellungen abrufen. Eine Desktop-Anmeldung beendete die Webpartie. Die erfolgreiche Rücksetzung im Browser trennte anschließend den Desktop. Passwortwechsel, Abmeldung, Neuregistrierung, aktive Sperre und lokale Kontopflege wurden ebenfalls geprüft. Bei der Umstellung muss sich jeder einmal neu anmelden. Die neue Welt beginnt mit leeren Inventaren.

## Einstieg ab 0.4.11

Die Titelansicht verwendet die bisherigen Motive für Tag und Nacht, den Schriftzug und die variablen Schriften Manrope und Space Grotesk. Die Dateien unter `godot/ui/art` sind auch die Bildquelle des alten Browser-Builds. Die beiden Schriften stammen aus den vorhandenen Fontsource-Paketen in der lateinischen Fassung. Die Lizenztexte liegen den Exporten bei.

Der Desktop verbindet sich mit `https://r4craft.r4server.eu`. Für den isolierten Test ausschließlich `-- --local-ca=<absoluter Pfad zur Test-CA>` verwenden. Das legt das Ziel auf `https://127.0.0.1:18444` fest. Unter Wine den Pfad mit `Z:/` beginnen. Lokale Sitzungen haben einen eigenen Eintrag im Schlüsselspeicher.

„Angemeldet bleiben“ speichert auf Wunsch nur den widerrufbaren Sitzungsschlüssel. Windows verwendet [Credential Manager](https://learn.microsoft.com/en-us/windows/win32/api/wincred/nf-wincred-credwritew), Linux [secret-tool](https://manpages.debian.org/trixie/libsecret-tools/secret-tool.1.en.html) mit dem Secret Service der Desktopsitzung. [Godot übergibt den Schlüssel über eine Pipe](https://docs.godotengine.org/en/stable/classes/class_os.html#class-os-method-execute-with-pipe). Fehlt der Dienst oder scheitert die Speicherung, bleibt die Anmeldung auf den laufenden Prozess beschränkt. Abmelden widerruft die Sitzung auf dem Server und entfernt den gespeicherten Eintrag.

Eingabe führt zum nächsten Feld oder sendet die Angaben. Tab wechselt das Bedienelement. Esc führt aus Formularen zurück. Im Spiel öffnet Esc das Menü. Dort führt „Zum Titel“ zurück. Erst nach Bestätigung von Welt und eigener Figur verschwindet die Ladeansicht.

## Streaming im lokalen Test

Mit 0.4.12, Seed 13 und einer Verbindung wurden bei Radius 6 insgesamt 137 Chunks geladen. Währenddessen trafen 33 Bewegungsstände ein. Die größte Nachricht des Ausschnitts umfasste 5.749 Byte. Beim Wechsel zu Radius 1 kamen 128 Freigaben an. Der Server behielt nach der Nachlaufzeit neun Chunks und nach dem Trennen keinen. Ein künstlicher Abschnitt mit 24.576 wechselnden Blockwerten wurde in zwölf Blockteilen und einem leeren Objektteil von Rust an Godot übergeben. Godot hat die Revision erst im letzten Schritt übernommen und eine Freigabe mit fremder Welt-ID ignoriert. In Chromium benötigte die erste Freigabe der eigenen Figur nach dem Verbindungsstart 3,04 Sekunden und 30.806 Byte im WebSocket. Das ist eine einzelne Messung mit Softwaregrafik auf dem Testhost.

## Bewegungsvergleich 0.4.13

Für die Fälle aus [Entwicklung.md](Entwicklung.md) hat Rust die Eingaben, bestätigten Bewegungsstände und Endpunkte in Temp ausgegeben. Godot hat daraus die Vorhersage bei 60 und 240 Bildern pro Sekunde für alle drei bzw. zwölf Bildphasen des 50-ms-Intervalls berechnet. Geprüft wurden Gehen, 450 ms Serverpause, 450 ms gebündelte Eingaben, ein Wandkontakt, ein Stamm, Uferausstieg mit Stopp nach 1.521 ms, Springen, Schleichen, Rennen und 300 ms Hin- und Rückweg. Der Lauf über vier Sekunden ergab 18,6 Blöcke beim Gehen, 7,2 beim Schleichen und 26,4 beim Rennen.

Am Ufer versetzte der alte Algorithmus die Figur während eines Teilschritts um bis zu 0,096875 Blöcke zurück. Beide Implementierungen suchen beim Hochsteigen jetzt den letzten freien Kontaktpunkt an der Kante. Alle 150 Kombinationen endeten ohne messbaren Rücksprung und innerhalb 0,00002 Blöcken vom bestätigten Ergebnis. Eine fehlende Landschaft bleibt eine feste Grenze. Die Luft wird alle fünf Schritte auf Augenhöhe geprüft und unter Wasser angezeigt.

## Spielstand und Sicherung ab 0.4.14

Die Simulation übergibt die geänderten Figuren, Blöcke und Revisionen alle 100 Schritte an den Schreibdienst der Welt. Dieser führt die SQLite-Transaktionen nacheinander aus. Eine ältere Revision darf eine neuere nicht ersetzen. Ungespeicherte Abschnitte bleiben im Cache. Beim Verlassen, vor einer Sicherung und beim Dienststopp wartet der Server auf die Bestätigung. `GET /api/status` liefert den zuletzt bestätigten `save_tick`, `backup_ms` als Zeitpunkt der letzten Sicherung im laufenden Prozess sowie `save_failed` und `maintenance`. Bei einem Schreibfehler bleibt die Wartung bis zur Prüfung der Datenablage und einem Neustart aktiv.

Alle sechs Stunden und beim ersten Start ohne vorherige automatische Sicherung entsteht unter `R4_DATA/backups/<Zeit>-<UUID>/` ein eigener Ordner. `server.json` und `world.json` enthalten die gemeinsame Kennung, Typ, Erstellungszeit, Spielversion, Format, Welt-ID und Generatorstand sowie die jeweiligen SHA-256-Prüfsummen und Dateigrößen. Ohne aktive Welt gibt es nur die Serversicherung. Die letzten 14 automatischen Sicherungsläufe mit Welt und bis zu 14 reine Serverläufe werden getrennt von manuellen und Vorabkopien aufbewahrt. SIGHUP fordert im laufenden Dienst eine manuelle Sicherung an. Auf die Bestätigung im Dienstprotokoll warten.

Für den gestoppten Testserver mit eigenem `R4_DATA` sind folgende Befehle vorgesehen. Die Umgebungsvariable `server` im Beispiel zeigt auf das neu gebaute Programm. Das Ziel der vollständigen Wiederherstellung muss neu sein, der übergeordnete Ordner bereits existieren.

~~~bash
kopie=$("$server" backup)
"$server" restore-full "$kopie" "$R4_DATA-kopie"
"$server" restore-world "$kopie"
~~~

Der letzte Befehl ist eine eigenständige Alternative für die aktive Testablage. Er erstellt zuerst eine Vorabkopie und schaltet dann eine neue Welt-ID mit dem gesicherten Inhalt aktiv. Die Kontodaten und die vorherige Weltdatei bleiben erhalten. Die vollständige Wiederherstellung verwirft alte Sitzungen, Freigaben und Einmalcodes und setzt `requested` auf `stop`. Das separat verwaltete Zugangspasswort über `PASS_FILE` bereitstellen oder neu setzen. Vor dem Kopieren werden Zusammengehörigkeit, Formate, Größe, Prüfsummen, SQLite-Integrität und freier Platz geprüft. Sicherungen aus 0.3.X bleiben beim damaligen Wiederherstellungsverfahren.

Im isolierten Test wurden 16 automatische Läufe auf 14 reduziert. Zwei manuelle Sicherungen und eine Vorabkopie blieben erhalten. Falsche Formate, vertauschte Manifeste und eine veränderte Datenbank wurden abgewiesen. Nach dem Wiederanlauf aus einer manuellen Sicherung waren die Position und die persönliche Tastenbelegung des Beispielkontos wieder vorhanden. Ein absichtlich abgebrochener Schreibvorgang in einer weiteren Testkopie löste die Wartung aus.

## Kalender und Wetter ab 0.4.15

Der erste Start verankert die Spieltage in der Zeitzone Europe/Berlin. Die Zählung läuft auch bei ausgeschaltetem Server weiter. Die Sternenuhr erhält die Tageszeit mit dem konfigurierten Versatz. Saison und Spieltag wechseln an der Berliner Datumsgrenze. Ein Vergleich mit der bisherigen Berechnung umfasste 60 Zeitpunkte und Versätze einschließlich der beiden Zeitumstellungen.

Bei gestopptem Testserver ändert `offset MINUTEN` die Tageszeit und `climate MODUS TEMPO` die Wettersteuerung. Modus 0 wählt die Automatik, 1 bis 10 erzwingen eine Wetterart. Tempo 0 hält das Wetter an, 1, 5, 20 und 60 lassen es laufen. `chart X Z [UTC_MILLISEKUNDEN]` liefert den Ausschnitt der Wetterkarte und die Ortsprognose für bis zu zwei Stunden. Die Karte und der Spielbetrieb verwenden dieselbe Rust-Berechnung mit den Höhen und Klimadaten des neuen Generators.

## Rucksack ab 0.4.16

E öffnet und schließt die 45 Plätze. 1 bis 9 wählen die Schnellleiste, 0 die freien Hände. Die Auswahl ist auch per Mausrad möglich. Ein Klick oder Ziehen nimmt einen Stapel auf, ein Rechtsklick die aufgerundete Hälfte. Am Ziel legt die rechte Maustaste ein Stück ab. Umschalt-Klick überträgt zwischen Tasche und Schnellleiste. Q legt ein Stück ab, Umschalt-Q den ganzen Stapel. F hebt einen anvisierten Gegenstand auf. Im Umkreis von 1,9 Blöcken erfolgt die Aufnahme automatisch, sofern die gesamte Menge Platz hat.

## Blockflächen und Wasser ab 0.4.17

Die Vorschau markiert einen freien Bauplatz türkis und einen belegten Platz rot. Mit der rechten Maustaste wird der ausgewählte Block gesetzt, mit gehaltener linker Maustaste abgebaut. Gras unter einem gesetzten Block wird Erde. Fels braucht eine Spitzhacke. Wie im bisherigen Spiel führt der Treffer mit bloßer Hand zu fünf Sekunden Schmerz und einer Handlungssperre. Die Frist übersteht auch eine Neuanmeldung.

Die Wasserwarteschlange fasst 2048 verschiedene Positionen. Alle vier Simulationsschritte werden bis zu 24 Positionen verarbeitet. Quellen speisen die vier seitlichen Nachbarn und die Zelle darunter bis zur Fließtiefe vier. Fehlen an einer Grenze Daten, wartet die Position auf den Nachbarchunk. Offene Arbeit, Fließtiefen und Blockänderungen werden gemeinsam gesichert.

Im gemeinsamen Lauf mit 0.4.17 erreichten Browser, Linux und Windows über Wine in der Referenzwelt Revision 7. Zu den drei Lehmblöcken kamen drei Änderungen von Gras zu Erde. Nach der erneuten Anmeldung bestätigten alle drei die Mauer und die gleiche Z-Position 46,035 wie vor der Trennung. Bei der normalen Welt speichert die Weltdatenbank den Standort. Die kurzlebige Referenzwelt hält ihn beim Gerätewechsel im Speicher.

## Wald und erste Rohstoffe ab 0.4.18

Bruchsteine lassen sich mit F aufheben. Mit freien Händen und gehaltener linker Maustaste zerlegt man Reisighaufen, Moosstämme und Astgabeln. Erst das Fällen einer Rotbuche erfordert die Axt. Der Stamm fällt bevorzugt vom Spieler weg, sofern Hang und Hindernisse es zulassen. Stumpf und fünf Stammabschnitte lassen sich unabhängig bearbeiten. Die Chance auf eine Buchecker beim Fällen beträgt 25 Prozent.

Rechtsklick mit einer Buchecker auf freies Gras setzt eine junge Pflanze. Der Server zählt im 3×3-Bereich um jede aktive Figur 50 ms pro Simulationsschritt. Jede Wurzel zählt höchstens einmal. Größere Sichtweite und Zeit bei gestopptem Server verändern das Wachstum nicht. Nach 30 aktiven Minuten wird der Setzling zum Jungbaum, nach 60 zur ausgewachsenen Buche.

## Herstellen ab 0.4.19

C öffnet die Herstellung im Rucksack, E das Inventar. Vier Holz ergeben in 20 Sekunden eine Werkbank. Beim Platzieren dreht R die zwei Felder breite Vorschau. Auf beiden Hälften öffnen F, C oder Rechtsklick dieselbe Bank. Das Gras unter der Werkbank bleibt erhalten.

Rucksack und Werkbank haben je fünf Auftragsplätze. Zutaten werden beim Einstellen abgezogen. Ein Klick auf einen eigenen laufenden oder wartenden Auftrag gibt die Zutaten zurück, Überschüsse fallen zu Boden. Fertige Produkte landen im Rucksack oder in den neun gemeinsam genutzten Ausgabefächern. Fehlt dort Platz, wartet der erste fertige Auftrag. Der Abbau setzt eine leere Bank voraus.

Werkzeuge dauern im Rucksack zehn, auf der Bank fünf Sekunden. Axt, Schaufel und Schwert kosten je zwei Holz, die Spitzhacke drei. Aus einem Stamm werden an der Bank vier Holz. Beim Wiederbeitritt wertet der Server gespeicherte Endzeiten aus. Die Warteschlange bleibt auch an einer gerade nicht sichtbaren Bank aktiv.

### Holzfällen und Ausrüstung

K zeigt Erfahrung, Stufe und Rezepte. Ein vollständig zerlegter Stammabschnitt bringt einen Punkt. Bei 20 Punkten ist Stufe 1 erreicht. Die vier Holzrüstungen lassen sich dann an der Werkbank herstellen.

Im Rucksack mit E ein Teil auf seinen Ausrüstungsplatz ziehen oder den Platz anklicken. „Alle ablegen“ füllt die freien Plätze, der Rest bleibt angelegt. Ziehen dreht die Figur, das Mausrad vergrößert oder verkleinert die Vorschau. Die angelegten Teile sind für andere sichtbar. Die Anzeige reicht bis sechs Rüstungspunkte. Diese haben wie bisher keinen Einfluss auf den erlittenen Schaden.

### Beeren und Nahrung

Auf milden, ausreichend feuchten Wiesen wachsen Brombeeren und Walderdbeeren. Dunkle Früchte am hohen Strauch und rote Früchte am Boden zeigen die Reife. F erntet fünf Brombeeren oder zwei Walderdbeeren. Beim Entfernen mit dem Holzschwert fällt mit 25 Prozent Wahrscheinlichkeit ein Samen. Mit Rechtsklick auf freies Gras pflanzen. Eine Stunde nach dem Pflanzen oder Ernten sind wieder Früchte da, auch wenn zwischendurch niemand spielt.

Ein Rechtsklick isst eine Beere. Vor einer Werkbank öffnet er deren Menü. Die linke Maustaste für mehrere Bissen halten. Pro Sekunde bringt eine Brombeere zwei, eine Walderdbeere vier Nahrung. Loslassen beim fortlaufenden Essen, ein Wechsel des Platzes oder ein geöffnetes Menü bricht den aktuellen Bissen ab.

Eine Figur startet mit 100 Nahrung und verbraucht alle 15 Sekunden im Spiel einen Punkt. Der Rest des Intervalls bleibt beim Ausloggen gespeichert. Ohne Nahrung halbiert sich das Bewegungstempo und die natürliche Heilung pausiert.

### Überleben und Wiedereinstieg

Die Balken links oben zeigen Leben, Nahrung und beim Tauchen den verbleibenden Atem. Stürze und Luftmangel verursachen Schaden. Bei ausreichender Nahrung und Luft heilt alle zehn Sekunden ein Punkt. Die Anzeige unter den Balken zählt den Schutz beim Einstieg herunter. Beim Beitritt gilt er für 9,5 Sekunden, nach dem Tod und nach einem Reset für zwölf Sekunden. Währenddessen pausiert die Heilung.

Am Todesort siehst du die Ursache sowie X, Y und Z. Erst „Wieder einsteigen“ bringt dich zu einem freien Platz. Deine Gegenstände und deine Karte bleiben erhalten. Bei einem normalen Beitritt prüft der Server die letzte Position auf festen Boden, freien Platz und Luft.

Esc öffnet das Spielmenü. Die Onlinewelt läuft dabei weiter. „Charakter zurücksetzen …“ erfordert eine zweite Bestätigung. Sie löscht in dieser Welt den Rucksack, die angelegte Ausrüstung, die persönlichen Aufträge, die Erfahrung und die Erkundung der eigenen Figur. Werkbänke und deren gemeinsame Aufträge gehören zur Welt. Das Konto und seine Einstellungen bleiben erhalten.

### Persönliche Karte

M öffnet und schließt die Karte. Ziehen verschiebt den Ausschnitt, das Mausrad zoomt zur Mausposition. „Zentrieren“, Pos1 oder die Leertaste folgen wieder der eigenen Figur. Der goldene Pfeil zeigt die Blickrichtung. In der Spielerliste blendet der Kreis eine Markierung ein oder aus. Ein Klick auf den Namen zentriert die Karte auf diese Person.

Die Karte zeigt die natürliche Landschaft des neuen Generators. Unter der Maus stehen X, Z, Höhe und Biom. Die Erkundung zählt in einem Kreis von 24 Blöcken um die vom Server bestätigte Position. Eine andere Person zu beobachten erweitert die eigene Erkundung nicht. Der Wiedereinstieg erhält bisherige Entdeckungen, die Strecke dorthin bleibt verdeckt.

### Mitspieler und Weltchat

Namen erscheinen bei freier Sicht. Alle sehen den zuletzt bestätigten Gegenstand in der Hand, angelegte Rüstung und die Bewegung der nahen Figuren. Außerhalb der sichtbaren Umgebung gibt es bei offener Karte nur noch Positionsmarkierungen.

Enter oder die Eingabetaste am Ziffernblock öffnet den Weltchat. Während des Schreibens ruht die Steuerung. Erneut Enter sendet, Tab oder Esc verwirft den Entwurf. Pro Person sind vier Nachrichten in fünf Sekunden und 240 Zeichen je Nachricht möglich. Bis zu drei Meldungen bleiben acht Sekunden im Bild. Beim Schreiben sind die letzten 60 Zeilen dieser Sitzung einsehbar. Die Trennung löscht diesen Verlauf.

### Hand und Gegenstände

Die rechte Hand nutzt für Werkzeuge dieselben Griffe wie die Figur im Inventar und andere Spieler. Ein Antippen führt eine Bewegung bis zum Ende aus. Gedrückthalten wiederholt sie während des Abbaus. Beim Essen wandert die Beere zum Mund. Reduzierte Bewegung dämpft das Ausholen und schaltet das Wippen beim Gehen aus. Bei einer Handverletzung wird das Handsymbol rot. Die Meldung zur Freigabe kommt vom Server.

Die Geometrie aus R4Craft 0.3.29 liegt als GLB in `Source/godot/world/models/`, die lokalen Griffpunkte und Phasen in `Source/contracts/grips.json`. Nur bei Änderungen an den ursprünglichen Modellen ist die Konvertierung mit `node Source/next/models.mjs` aus dem Projektstamm nötig. Godot lädt die fertigen Ressourcen direkt. Die Ego-Hand verwendet einen eigenen Tiefenpuffer unter den Bedienflächen.

### Steuerung und Einstellungen

Im Hauptmenü und im Spiel über Tab lassen sich Darstellung, Steuerung und Ton ändern. Ein Klick auf eine Belegung wartet auf eine neue Taste. Eine bereits verwendete Taste tauscht die beiden Aktionen. Esc beendet die Eingabe. „Speichern“ übernimmt die Werte für das Konto, „Abbrechen“ verwirft die Vorschau. Die drei Clients lesen auch die gespeicherten Tasten aus 0.3.29. Fenstergröße und Vollbild liegen auf dem Desktop separat in `user://window.cfg`.

Ein Klick ins Spiel fängt die Maus. Bei gefangener Maus bleibt in Inventar, Karte, Chat und Menü ein goldener Zeiger bedienbar. Tab schließt die Ansicht. Mit Esc lässt sich die Maus freigeben, im Browser kann das der Browser selbst übernehmen. Der erste Klick nach der Freigabe dient nur dem Mausfang. Mit gedrückter mittlerer Maustaste lässt sich auch ohne Mausfang die Blickrichtung ändern. Ein Fensterwechsel beendet laufende Eingaben.

F3 zeigt Client, Server, Protokoll, Renderer, Threadmodus, Position, Sichtweite und die letzten Bildzeiten einschließlich des 95. Perzentils. Der Meshwert misst den letzten Aufbau auf dem Hauptthread einschließlich Übergabe an die Grafikkarte. Die Blockdaten sind separat vom Speicher der Engine und der Grafik ausgewiesen. Ein Strich kennzeichnet nicht verfügbare Messwerte. Beim Netzwerk sind der Abstand der Serverbilder, ausgefallene Zwischenbilder, Ping, Eingaben und Aktionen ohne Bestätigung, Zeit seit dem letzten bestätigten Eingabefortschritt und Positionskorrekturen sichtbar. Unter hoher Grafiklast enthält der Ping auch die Wartezeit bis zur Verarbeitung im Client.

### Bildreferenz am Flussbogen

Der offline erzeugte Ausschnitt hat Startwert 13, Maßstab 1 und Meereshöhe 28. Die Hütte, der Zaun und die Obstwiese gehören ausschließlich zu diesem Vergleich. Der Generator und der Server starten weiterhin mit einer unbebauten Welt. Im Spielpaket liegen drei aus dem Wiesenblick gerenderte Titelbilder. Beim Wechsel der Tagesansicht erscheint dazwischen die Dämmerung.

Aus dem Projektstamm mit der gleichen Rust- und Godot-Umgebung wie für das Spiel ausführen.

```sh
mkdir -p Temp/v04
cargo run --manifest-path Source/rust/Cargo.toml --release --locked --example valley >Temp/v04/valley.json
python3 Source/next/export.py --valley
Temp/v04/build/valley/linux/R4Craft.x86_64 -- --set=album --output="$PWD/Temp/v04/bilder"
```

Ohne Zusatzargumente wechseln 1 bis 5 zwischen Wiese, Fenster, Ufer, Wald und Höhle. Die Leertaste wechselt die Lichtstimmung. `--set=title` rendert die Titelbilder in der gewählten Fensterauflösung. `--radius=4` ist der Standard. Die Testdaten befinden sich nur in `Temp/v04/build/valley/`. Die normale Auslieferung erfolgt ohne `--valley`.

Das Gelände verwendet auf WebGL 2 und Desktop denselben Shader. Er variiert Material und Farbe anhand der Weltposition und blendet feine Muster anhand des Pixelabstands aus. Die vier angrenzenden Spalten bestimmen die Helligkeit jeder Blockecke. Beim Chunkwechsel bekommt der Meshaufbau eine eigene Kopie des Randes und der Schatten benachbarter Baumkronen. Nach Änderungen aktualisiert der Client den betroffenen Bereich. Das gerichtete Licht verwendet zwei Schattenbereiche bis 31 Blöcke.

### Licht und Lesbarkeit

Die Sonnenhöhe, Tageslänge und Saison kommen vom Server. Der Himmel tastet die Wolken in Weltkoordinaten ab. Wind bewegt die Wolkenschichten, bei reduzierter Bewegung ruht der Windversatz. Bei tief stehender Sonne unterscheiden sich der rosa Morgen und die orangeviolette Abenddämmerung. Der Mond übernimmt schrittweise die Richtung der einzigen Schattenquelle. Nachts liegen blaue Nebelschichten bevorzugt über tieferen, offenen Flächen. In der Testhütte sitzen drei kleine, schattenlose Leuchten an den Fenstern.

Mit `--set=seasons` anstelle von `--set=album` rendert die lokale Bildreferenz 60 Vergleichsbilder. Die Dateinamen beginnen mit Jahreszeit, Blickpunkt und Tagesphase, jeweils ab null. Für diesen Durchgang stehen eine Figur und ein markierter Block vor der Kamera. Am Fenster sieht die Kamera leicht nach unten auf einen zusätzlichen Felsblock. Die Bilder dienen der Lesbarkeitsprüfung. Für die spätere Messroute gelten die unveränderten Kameras ohne diese Hilfen.

### Wasser und Wetter ab 0.4.29

Der Wasserpass kombiniert die bereits gezeichnete undurchsichtige Szene mit dem gemeinsamen Himmelsmodell. Er schreibt die Tiefe der vordersten Fläche. Wellen, Schaum, Fallkanten und Tropfen verwenden Weltkoordinaten. Vier Säulen je Eckpunkt bestimmen Tiefe und Ufer. An 1.812 gemeinsamen Abtastpunkten der Referenzlandschaft stimmten die Strömungsvektoren der Nachbarn überein. Das Setzen eines Uferblocks an der Grenze von Chunk −1 zu 0 änderte Tiefe, Schaum und Helligkeit auf beiden Seiten gleich.

Nahe der Kamera gibt es höchstens 540 Regentropfen oder 304 Schneeflocken. Bei reduzierter Bewegung oder weniger als 80 Prozent Renderauflösung halbiert sich die Zahl. Die oberste getroffene Oberfläche jeder Säule begrenzt den Niederschlag. Nässe und Schnee folgen den vom Server über die vorangegangene Wetterlage integrierten Werten. Kollision und Abbau bleiben unverändert.

Der Blitzschalter betrifft auch die diffuse Aufhellung. Der Ton folgt über den Umgebungsregler nach der Entfernung geteilt durch 343 Blöcke pro Sekunde. Im lokalen Gewitterversuch blieb die Aufhellung bei deaktivierten Blitzen aus, der Donner folgte nach 570 ms. Die Vergleichsbilder umfassten auch Starkregen, Schnee, den Blick an der Wasserlinie und das Abtauchen.

### Wiesen und Kronen ab 0.4.30

Pro Chunk teilen sich Stämme, Zweige, Sammelobjekte, Werkbänke, Sträucher und Früchte dasselbe Würfelmesh. Die Gruppe für kleine Details endet separat und wirft keine zusätzlichen Schatten. Die Hauptform bleibt erhalten. Der Shader blendet feine Zweige, Obst und kleinere Kronenteile über ihre Größe aus. Die aus sechs Dreiecken aufgebauten Grasbüschel verlieren zuerst ihre seitlichen Halme. Der Grasregler reicht von 5 bis 40 Blöcken. Die Automatik nimmt das Vierfache des Chunkradius.

Wind und Böen folgen dem lokalen Wetter. Die Wurzeln bleiben stehen. Im Herbst fallen in Kameranähe bis zu 54 Blätter. Im Winter bleiben die verzweigten Silhouetten und die Sammelobjekte erkennbar. Ausgeschaltete bewegte Details stoppen das Schwanken und das fallende Laub. Der Server verwendet in allen Jahreszeiten dieselben Treffflächen.

Im lokalen Vergleich blieben diese Treffflächen bei Wind, Jahreszeiten- und Reglerwechsel gleich. In einer ebenen Probe mit 195 Grasbüscheln verdeckten ein gebauter Block und dann ein Strauch jeweils genau ein Büschel. Bei der Reife kamen zehn Fruchtteile hinzu. Nach dem Entfernen waren wieder 195 Büschel sichtbar. Das ursprüngliche Limit von 192 verursachte Lücken am Rand dichter Wiesen und ist auf eine volle Schicht von 256 angehoben.

### Klang und Musik ab 0.4.31

Die 30 Originalpartituren in `Source/godot/audio/scores.json` sind die gemeinsame Quelle für beide Spielgenerationen. Der Dirigent berechnet jeweils den nächsten der 48 Takte. Er übernimmt Tonart, Tempo, Melodie, Akkordwechsel und die Staffelung der Stimmen. Die Pausen dauern 310 bis 900 Sekunden. Beim Wechsel vom Titel zur Spielwelt beträgt der Übergang sechs Sekunden. Die Auswahl unterscheidet Menü, Morgen, Tag, Abend, Nacht, Regen, Gewitter, Winter und Höhle. Ein gerade gespielter Titel wird bei der nächsten Auswahl übersprungen.

Die Instrumente, die frühen Reflexionen und die Umgebungsgeräusche lassen sich mit `node Source/next/sound.mjs` deterministisch neu erzeugen. Das Skript verarbeitet auch die 48-kHz-Stereoaufnahme `client/talregen.wav` zu einer kürzeren Monoschleife mit 350 ms Überblendung für die räumliche Wiedergabe. Die Aufnahmen `tss.wav` und `plopp.wav` werden direkt übernommen. Die eingecheckten WAV-Dateien und Imports reichen zum Export.

Beim Vergleich in Chromium unter WebGL 2 ohne Threads diente derselbe achtsekündige Abschnitt aus „Lichttal“ als Quelle. Die Eingabezeit bis zum ersten Signal über 0,005 wurde am Eingang der Audioausgabe gemessen. Die drei Durchgänge je Modus liefen mit einem Web-Audio-Analyser im Testbrowser.

| Modus | Verzögerung in ms | Spitzenpegel | Effektivwert am Ende des ersten Messfensters |
| --- | --- | --- | --- |
| Sample | 67,0 / 54,2 / 57,8 | 0,286 | 0,076 bis 0,078 |
| Stream | 99,1 / 107,6 / 102,0 | 0,202 | 0,054 bis 0,055 |

Beide Wege nutzten dieselben 71.791 Byte importiertes Audiomaterial. Der Stream war etwa 3 dB leiser. Das ist eine Signalmessung auf dem Host ohne Lautsprecherausgabe. Zum Vergleich der Klangfarbe auf echter Hardware muss der Pegel angeglichen werden. Bei gleicher Datenrate würden alle 5.649 Sekunden Musik als fertige Abschnitte rund 51 MB benötigen. Die drei gemeinsam verwendeten Instrumente und Noten benötigen zusammen 158.327 Byte. Die importierte Klangbibliothek umfasst insgesamt rund 607 KiB.

Im Web gilt der schnelle Sample-Modus. Der [Godot-Leitfaden zum Webexport](https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_web.html#audio-playback) beschreibt die Einschränkungen bei Echtzeiteffekten. Hall ist deshalb im Klangmaterial enthalten. Echos werden als eigene Stimmen geplant. Die Raumwirkung entsteht durch Position, Pegel, Tonhöhe und das längere Echo unter der Erde. Bis zur ersten Interaktion bleibt der Browser stumm. Gesamtlautstärke und Fokus gelten für alle laufenden Stimmen. Musik, Effekte und Umgebung haben getrennte Regler.

## Grafikprofile und Messweg ab 0.4.32

**Standardgrafik** verwendet vier Chunks Radius, eine 3D-Auflösung von 100 Prozent und automatisch 16 Blöcke Gras. **Sparsam** verwendet zwei Chunks, 50 Prozent der Breite und Höhe sowie acht Blöcke Gras. Schrift und Menüs bleiben bei voller Auflösung. Die Auswahl verändert nur diese drei Regler. Sichtfeld, Helligkeit, Bewegung, Blitze und die übrigen persönlichen Einstellungen bleiben erhalten. Abbrechen stellt die vorherigen Werte wieder her.

Das Serverlimit bleibt für alle bei sechs Chunks. Die Messungen rechtfertigen aktuell keine zusätzlichen Fernbereiche für Desktop. Der Server priorisiert die nächsten Chunks, begrenzt die Warteschlange auf vier und liefert pro Tick höchstens zwei vollständige Chunkaufträge je Verbindung. Wachstum bleibt auf die neun umgebenden Chunks begrenzt, Erkundung auf 24 Blöcke. Trefferprüfung und Bekanntgabe anderer Spieler behalten die bisherigen eigenen Grenzen. Im lokalen WSS-Lauf kamen erst neun, dann 69 und bei Radius sechs 137 Chunks an. Beim Zurückschalten auf den internen Einstiegsradius wurden 128 entfernt. Nach dem Ablauf der Cachefrist blieben neun und nach der Abmeldung null Chunks und null Aufträge übrig.

### Vergleich wiederholen

Die Messung verwendet den oben beschriebenen Export mit `--valley`. Wiese, Fenster, Ufer, Wald und Höhle liegen im selben Tal. Die Kamera blickt mit 73 Grad Sichtfeld in die festgelegte Richtung. Alle Bilder verwenden 13:30 Uhr im Frühling, 24 Prozent Bewölkung, dasselbe Windfeld und dieselbe feste Animationsphase. Die Programme laden zuerst die nahe Umgebung. Sobald die neun Chunks vorliegen, bewegt sich die Kamera zum ersten Mal. Die Messung enthält weder Anmeldung noch Serverlaufzeit.

~~~bash
python3 Source/next/export.py --valley
Temp/v04/build/valley/linux/R4Craft.x86_64 --resolution 1920x1080 -- --set=profile --output="$PWD/Temp/v04/tour-linux"
wine Temp/v04/build/valley/windows/R4Craft.exe --resolution 1920x1080 -- --set=profile --output="Z:$PWD/Temp/v04/tour-windows"
~~~

Für den Browser den lokalen Caddy mit `R4_WEB="$PWD/Temp/v04/build/valley/web"` und den oben beschriebenen Testzertifikaten starten. Der Firefox-Lauf braucht eine grafische Sitzung oder ein virtuelles Display mit genügend Platz. Die beiden Läufe nacheinander starten.

~~~bash
node Source/next/tour.mjs firefox profile
node Source/next/tour.mjs chromium profile
~~~

`profile` erfasst je Ort vier Aufwärmbilder und 20 weitere Bildintervalle. Die Messung endet jeweils vor der Aufnahme. `compact` erfasst das sparsame Profil mit acht Intervallen. `probe` vergleicht dieselben beiden Orte mit und ohne Schatten sowie bei halber interner Auflösung. `travel` wiederholt die Strecke dreimal und kehrt zur Wiese zurück. Der Modus prüft die Freigabe über Gebietswechsel. Auf dem Host lief dieser längere Durchgang in 640 × 360 unter Linux. Nach 405 geladenen und 336 verworfenen Chunks standen an der Wiese jedes Mal wieder 69 Geländemeshes, 296 Knoten und 14.341.464 Byte Renderpuffer.

### Ergebnisse auf dem Entwicklungshost

Der KVM-Gast stellt sechs virtuelle AMD-EPYC-Kerne und 11,7 GiB Arbeitsspeicher bereit. Eine Grafikkarte ist nicht eingebunden. Die Desktop-Pakete nutzen Mesa 25.0.7 mit llvmpipe über Xvfb, das Windows-Paket unter Wine 10. Die Browser verwenden WebGL 2 ohne Threads. Firefox nutzt llvmpipe, Chromium SwiftShader. Alle vier Ergebnisse gelten für Software-Rendering. Die angestrebten 60 Bilder pro Sekunde bei 1080p und Radius vier wurden hier verfehlt. Eine Messung auf einem PC mit Grafikkarte steht aus.

Vor der Optimierung lagen die Bildzeiten auf Wiese und im Wald unter Linux bei 127 und 138 ms, ohne Schatten bei 52 und 62 ms. Die Schattenkarte verwendet jetzt eine Projektion mit 2.048 Pixeln Kantenlänge und 24 Blöcken Reichweite. Zuvor waren es zwei Teilbereiche, 4.096 Pixel und 31 Blöcke. Die Zeichenaufrufe der beiden Ansichten sanken zusammen mit der Begrenzung entfernter Grasgruppen von 164 auf 139 und von 147 auf 119. In Chromium hatte auch die 3D-Auflösung starken Einfluss. Im Vorversuch sanken die Zeiten dort bei halber interner Auflösung von 1.063 auf 472 und von 2.089 auf 899 ms.

Himmel und Wasser teilen eine kleine Tabelle für die Wolkendichte. Der Test dieser Änderung allein zeigte unter Linux keinen eindeutigen Zeitgewinn. Die vorberechneten Werte dienen auch der Übereinstimmung der beiden Shader über unterschiedliche Grafiktreiber. Der Geländeaufbau überspringt vollständig leere Höhenbereiche und verwendet je nach Kernzahl zwei bis vier parallele Aufträge auf Desktop. Im Web bleibt die Arbeit in kleine Abschnitte geteilt. Das Dämmerungsbild nutzt dieselbe Kompression wie die übrigen Titelbilder. Die Klangbibliothek bleibt bei den kurzen, komprimierten Aufnahmen aus 0.4.31.

Die folgenden Werte sind Millisekunden. Das Zahlenpaar je Blickpunkt nennt Median und 95. Perzentil der Bildzeiten. Die weiteren Zeilen geben erste Kamerabewegung, Aufbau des ersten Ausschnitts, längsten weiteren Aufbau und gemessene Spitzen an. „CPU“ und „Grafik“ sind die höchsten Mediane der von Godot gemessenen Viewport-Zeiten. Sie überlappen sich und werden nicht addiert. Beide WebGL-Implementierungen stellten keinen GPU-Zeitmesser zur Verfügung. Godots CPU-Zeit im Browser erfasst das Abschicken der Zeichenbefehle, die Rasterisierung erfolgt getrennt.

### Standardgrafik bei 1920 × 1080

| Messung | Linux | Windows mit Wine | Firefox | Chromium |
| --- | --- | --- | --- | --- |
| Wiese | 81 / 89 | 94 / 138 | 92 / 101 | 805 / 911 |
| Fenster | 70 / 77 | 108 / 185 | 86 / 106 | 1.376 / 1.488 |
| Ufer | 81 / 91 | 119 / 136 | 103 / 114 | 941 / 992 |
| Wald | 80 / 87 | 158 / 214 | 93 / 119 | 1.420 / 1.702 |
| Höhle | 70 / 83 | 127 / 144 | 83 / 94 | 1.144 / 1.167 |
| Erste Bewegung ab Szenenbeginn | 729 | 2.034 | 6.494 | 4.727 |
| Erster Aufbau | 1.582 | 2.866 | 7.728 | 27.926 |
| Längster weiterer Aufbau | 1.171 | 2.207 | 3.056 | 36.453 |
| Größte Bildzeit beim Laden | 241 | 597 | 4.232 | 2.617 |
| Maximaler Meshaufwand im Hauptthread | 5,6 | 11,2 | 28,0 | 30,1 |
| CPU | 71,8 | 99,5 | 1,0 | 1,1 |
| Grafik | 75,6 | 101,5 | – | – |

Ab Navigation einschließlich Transfer und Start waren es 8,11 Sekunden bis zur ersten Bewegung in Firefox und 6,10 in Chromium. Die Messversion mit eingebetteter Landschaft lud 12,34 MB über den lokalen HTTPS-Proxy. Die RSS-Höchstwerte eines Webinhaltsprozesses lagen bei 447 bzw. 422 MiB. Der getrennte GPU-Prozess von Chromium brauchte bei 320 Sekunden Laufzeit 1.702 CPU-Sekunden. Reine Softwaregrafik auf diesem System begrenzt daher insbesondere diesen Browser.

Bei gleicher Kamera wurden die fünf Bilder je Plattform mit Linux verglichen. Die Stichprobe jedes 17. RGB-Kanalwerts zeigte pro Bild im Mittel höchstens 0,24 Stufen Abweichung auf der Skala von 0 bis 255. 95 Prozent der Kanalwerte wichen um höchstens eine Stufe ab. Die Sichtprüfung umfasste das Wasser vor der Hütte, Schatten an den Fenstern, Nebel im Wald und den Übergang in die Höhle. Wine meldete wie zuvor eine fehlende Dispatcher-Funktion und konnte die SDR-Weißstufe nicht auslesen. Alle fünf Aufnahmen und Messungen gelangen.

### Sparsam bei 1920 × 1080

| Messung | Linux | Windows mit Wine | Firefox | Chromium |
| --- | --- | --- | --- | --- |
| Wiese | 53 / 75 | 62 / 68 | 53 / 70 | 243 / 270 |
| Fenster | 47 / 53 | 89 / 91 | 53 / 56 | 369 / 413 |
| Ufer | 52 / 56 | 65 / 101 | 52 / 57 | 246 / 312 |
| Wald | 47 / 64 | 85 / 127 | 54 / 64 | 384 / 436 |
| Höhle | 38 / 42 | 64 / 90 | 57 / 63 | 289 / 338 |
| Erste Bewegung ab Szenenbeginn | 1235 | 1361 | 3420 | 5597 |
| Erster Aufbau | 578 | 1000 | 3303 | 5541 |
| Längster weiterer Aufbau | 428 | 521 | 1429 | 4257 |
| Größte Bildzeit beim Laden | 249 | 527 | 2203 | 2037 |

Hier werden 21 Chunks anstelle von 69 gehalten. Auf der Wiese sank die Zahl der Zeichenaufrufe von 139 auf 75, im Wald von 119 auf 61. Die kleinere Einstellung hilft vor allem bei langsamer Pixelverarbeitung. Der einmalige Aufwand für die Engine und die erste Shaderübersetzung bleibt bestehen.

Im Sparprofil lag der mittlere absolute Farbunterschied pro Bild gegenüber Linux bei höchstens 0,22 von 255 Stufen. Im Firefox-Dauerlauf mit Standardgrafik führte die Strecke dreimal durch alle fünf Orte zurück zur Wiese. Bei jeder Rückkehr blieben dort 69 aktive Chunk-Meshes, 296 Knoten und 16.471.656 Byte Grafikpuffer übrig. Nach 405 geladenen und 336 verworfenen Chunks entsprach das wieder dem Ausgangszustand. Der Prozess verzeichnete ab der ersten Messung keinen weiteren RSS-Höchststand.
