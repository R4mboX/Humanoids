# R4Craft 0.4.X entwickeln

## Vergleich mit 0.3.29

Der laufende Webclient, die Node-Dienste und die bisherigen Daten bleiben bis zum geplanten Wechsel zusammen nutzbar. Neue Komponenten entstehen daneben unter `Source/`. Für die aktuelle Bedienung gelten [Spielanleitung](Spielanleitung.md), [Entwicklungsbetrieb](Entwicklung.md) und [Betrieb](Betrieb.md). Die letzte vollständige Fassung vor dem Neubau ist in Git unter `7d34151` zu finden.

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
