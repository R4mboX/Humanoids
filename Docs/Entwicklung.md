# R4Craft im Entwicklungsbetrieb

## Roadmap-Archiv

| Version | Inhalt |
| --- | --- |
| [0.3.X](Changelogs/V0.3.X.txt) | 29 abgeschlossene Unterversionen mit 118 erledigten Aufgaben. Letzte Spielversion dieser Reihe ist 0.3.29. |
| [0.2.X „Direction“](Changelogs/V0.2.X.txt) | 51 abgeschlossene und 4 verworfene Unterversionen. Die letzte Spielversion dieser Reihe ist 0.2.55. |
| [0.1.X „Boot“](Changelogs/V0.1.X.txt) | Erste spielbare Version mit Aufgaben und Abnahmen. |

Die Archive enthalten auch Zwischenstände. Den aktuellen Funktionsumfang beschreibt die [Spielanleitung](Spielanleitung.md).

## Lokaler Start

Benötigt werden Node.js 24 LTS ab 24.14, npm und ein Desktop-Browser mit WebGL 2. Alle Befehle beginnen im Projektstamm. Für die Entwicklung eine eigene Datenbank und ein eigenes Zugangspasswort verwenden.

~~~bash
mkdir -p Temp/dev
cd Source
export DATA_DIR="$PWD/../Temp/dev"
export PASS_FILE="$DATA_DIR/access.argon2"
npm ci
npm run check
npm test
read -rsp 'Lokales Zugangspasswort (8–256 Zeichen) ' entry
printf '%s' "$entry" | node dist/server/cli.js access
unset entry
node dist/server/cli.js init 413
npm start
~~~

Im Browser http://127.0.0.1:4071 öffnen. Der Entwicklungsserver bindet sich nur an die lokale IPv4-Adresse. Nach Codeänderungen mit Strg+C stoppen, mit `npm run build` neu bauen und mit `npm start` starten. Das Zugangspasswort und die Welt nur beim ersten Mal einrichten. Ein erneuter Aufruf von `init` bei aktiver Welt wird abgewiesen.

## Spielversion

Die Spielversion entspricht der zuletzt abgeschlossenen Unterversion. In `Source/` setzt `node next/set-version.mjs <Unterversion>` die gemeinsame Quelle `VERSION` und aktualisiert beide npm-Paketdateien. Der Build übernimmt sie in die Titelseite und nach `dist/VERSION`. Auch Godot-Exporte, Rust-Binärdatei, Panel und Release-Metadaten beziehen die Nummer aus `Source/VERSION`. Protokoll, Datenformate und Launcher besitzen eigene Versionsstände.

Die Funktionsübersicht, den isolierten Einstieg und die Messroute für den [Neubau ab 0.4.1](Neubau.md) gibt es separat.

## Aufbau

- `Source/shared/` enthält Nachrichtenstand, stabile Gegenstandsnummern, Rezepte, Gelände, Uhr und Bewegungsregeln. Vergebene IDs niemals für andere Inhalte wiederverwenden.
- `Source/server/` prüft Herkunft, Zugang, Sitzungen und Aktionen. Nur der Server verändert SQLite und veröffentlicht bestätigte Änderungen. Eine Simulation läuft mit 20 Schritten pro Sekunde.
- `Source/client/` enthält die deutschsprachige Oberfläche und die Darstellung im Browser. `Source/art/` enthält die unabhängige Miniaturlandschaft und den Schriftzug der Titelseite.
- `Source/admin/` ist die Oberfläche der internen Verwaltung. Ihr Ausgabeverzeichnis ist vom Spiel getrennt.
- `npm run build` erzeugt die Laufzeitdateien unter `Source/dist/`. Nur `dist/web/` darf öffentlich als Dateiverzeichnis verfügbar sein. Keine Entwicklungs- oder Serverdateien in das Webverzeichnis kopieren.
- `npm run check` prüft die TypeScript-Typen. `npm test` erzeugt für die Kernprüfungen eigene temporäre Daten unter `Temp/`.

## Eingaben und Mehrspielerbetrieb

Browser und Spielserver verwenden in 0.3.29 Protokoll 6. Die gemeinsame Konstante `PROTOCOL` steht in `shared/move.ts`. Die Verwaltung verwendet eine eigene Schnittstelle.

Bei jeder Änderung der Bewegungstasten und ungefähr alle 50 ms sendet der Browser die neue Eingabe mit einer fortlaufenden Nummer `seq`. Die Zeitspanne `span` in Millisekunden gehört zur vorherigen Eingabe. In `shared/motion.ts` teilen Browser und Server die Zeit in dieselben Bewegungsschritte auf. Der Server begrenzt die verfügbare Zeit und prüft Kollisionen. Ab der zuletzt bestätigten Position spielt der Browser nur die noch unbestätigten Eingaben erneut durch. Beim Anhalten entfällt so das Nachziehen der Kamera. Die Ausstiegshilfe in `shared/move.ts` prüft die Wasserlinie, die Standfläche und den Platz über der Figur.

Der Server bestätigt den Abbau mit Aktionsnummer, Blockposition, Startzeit und Dauer. Beim Abbruch verschwinden die Risse sofort. Die rechte Hand führt die begonnene Bewegung zu Ende. Erst der Server verändert Blöcke und Inventare. Der Weltchat läuft über dieselbe WebSocket-Verbindung. Der Server setzt den Absender aus der Sitzung ein. Der Verlauf bleibt im Speicher des Browsers und endet beim Verlassen der Welt.

`client/tools.ts` definiert die Griffpunkte und Bewegungsphasen der vier Holzwerkzeuge. `client/hands.ts` verwendet die Kameraposen für die Egoansicht. `client/figures.ts` befestigt dieselben Modelle an der rechten Hand der Mitspieler. `client/play.ts` löst Partikel und Geräusch in der Kontaktphase aus. Die Abbaudauer bestimmt der Server.

## Inventar, Aufheben und Spieldaten

`inventorySize` in `shared/items.ts` bestimmt die 45 persönlichen Plätze. Beim Betreten ergänzt der Server fehlende Plätze am Ende des gespeicherten Inventars. Die ersten neun Plätze gehören zur Schnellleiste. Die Taste **0** wählt die leere Hand. Vier separate Ausrüstungsplätze nehmen die Rüstung auf.

Der Katalog in `shared/items.ts` enthält mit Stand 0.3.29 zehn Blocktypen und 17 weitere Gegenstände. Die Reihenfolge innerhalb jeder Zeile entspricht den IDs im Spielstand.

| IDs | Einträge |
| --- | --- |
| 0–7 | Luft, Fels, Erde, Grass-Block, Sand, Wasser, Kies, Lehm |
| 17–18 | Firn, Grundgestein |
| 80–82 | Holz, Baumstamm, Buchecker |
| 83–87 | Holzaxt, Holzspitzhacke, Werkbank, Holzschaufel, Holzschwert |
| 88–91 | Holzhelm, Holzrüstung, Holzbeinschienen, Holzstiefel |
| 92–95 | Brombeere, Walderdbeere, Brombeerensamen, Walderdbeerensamen |
| 96 | Bruchstein |

Die Verwaltung erstellt die Blockliste aus den Einträgen mit `worldBlock`. Rezepte und Forschungen liest sie aus `shared/crafting.ts`. Von zehn Rezepten stehen fünf im Rucksack und neun an der Werkbank zur Verfügung. Die vier Werkzeuge lassen sich an beiden Stationen herstellen. Die Werkbank verarbeitet ab Level 0 einen Baumstamm zu vier Holz. Seit 0.3.26 erscheinen alle vier Rüstungsrezepte ab Holzfällen Level 1. Die Forschungsliste ist leer.

Der Rucksack und jede Werkbank haben je fünf Auftragsplätze einschließlich des laufenden Auftrags. Die Werkbank belegt zwei benachbarte Felder und hat neun Ausgabefächer. `server/game.ts` speichert die Bank mit Position, Drehung, Aufträgen und Ausgabe in `workbenches`. Die persönliche Warteschlange, Ausrüstung, Holzfällen-EP und Nahrung gehören zum Spielerstand in `players`.

`shared/berries.ts` definiert die Erntemengen, Nahrungswerte, die gemeinsame Wachstumsdauer der Beerenpflanzen und die getrennten Samenchancen für Bäume und Sträucher. `server/forest.ts` speichert auch die Beerenpflanzen und Bruchsteine eines Gebiets in `forest`.

`server/terrain-migration.ts` bereinigt in der Transaktion für Weltformat 4 auch komprimierte Änderungen, alte Blockausrichtungen und Stapel. Das Leeren eines abgeschafften Blocks wird als Luft gespeichert. Ein Feld ohne Änderung bleibt in gepackten Abschnitten als 65535 markiert. Die [Hinweise zu Weltformat 7](Betrieb.md#daten-und-sicherungen) beschreiben den Schutz bestehender Bauten bei der geänderten Höhlenerzeugung.

Beim Abbau speichert der Server die Blockänderung zusammen mit dem losen Stapel. Er berechnet dessen Fall in festen Zeitschritten und speichert den Landeort. Entfällt der Boden, fällt der Stapel weiter. 350 ms nach dem Aufsetzen geben Server und Browser die Aufnahme frei. Der Server prüft Sicht und Reichweite und speichert die Aufnahme zusammen mit dem Entfernen des Stapels. Nur eine erfolgreiche Aufnahme löscht den Gegenstand. `reset` erfordert eine Bestätigung, die aktuelle Inventarversion und einen sicheren Startplatz. Erst nach dem Speichern der neuen Spielfigur erhält der Client Inventar und Position.

Neue Welten benötigen eine trockene, freie Startfläche. Seit 0.3.28 wandelt der Server beim erfolgreichen Setzen eines Blocks den Grasblock direkt darunter im selben Bauvorgang in Erde um. Vorhandene Bauten bleiben beim Laden unverändert.

## Grafik und Klang

Der Schriftzug, die Blockmodelle, Texturen, Himmel, Weltdarstellung und Klänge stammen aus dem Projekt. Die beiden Titelbilder zeigen eine gesondert gerenderte Szene aus `Source/art/`. Das Spiel berechnet Materialien und Beleuchtung in `client/shaders.ts`, die Musik, Umgebungsgeräusche und Warnrufe per Web Audio im Browser. Three.js und die Schriftpakete für Manrope und Space Grotesk sind in `package-lock.json` festgelegt. Die Browserausgabe enthält die zugehörigen Lizenzhinweise und Schriftlizenzen.

## Wolken und Wasser in 0.2.X

`client/clouds.ts` berechnet einmalig eine nahtlos wiederholbare Textur mit Dichtewerten und Gradienten für die Beleuchtung. Himmel und Wasser lesen dieselbe Textur. Die höhere Sichtweite ergänzt eine zweite, versetzt wandernde Detailschicht. Der Gelände-Worker ermittelt an jeder Wasserkante das Gefälle im benachbarten Gelände. Er erzeugt die Fallfläche im Wassernetz des oberen Abschnitts. Der Shader bewegt die Streifen abwärts und zeichnet Schaum am Auftreffpunkt. Die Simulation auf dem Server bleibt unabhängig davon.

Ab 0.2.53 verwenden Browser und Spielserver Protokoll 5. Nach dem Wechsel das Spiel im Browser neu laden. Die Verwaltung verwendet weiterhin ihre eigene Schnittstelle.

## Bewegung, Speichern und Handschlag in 0.2.55

Bei einem bestätigten Treffer gegen einen stehenden Stamm sendet der Server seit 0.2.54 `hurtHand` mit `trunk`. Der Browser spielt einen einzelnen Schlag von 330 ms unabhängig vom Abbau und von der Dauer des Klicks. Beim Kontakt ertönt der Schmerzlaut. Die Sperrfrist von fünf Sekunden bestimmt der Server.

Der Server verarbeitet bis zu 600 ms aufgestaute Eingaben in Reihenfolge, begrenzt durch die verstrichene Serverzeit. Bei mehr als 600 ms oder mehr als 64 Eingaben verwirft er den überalterten Stapel und meldet die letzte verworfene Sequenz. Bleiben weitere Bestätigungen aus, endet die Vorhersage nach 700 ms. Kleine horizontale Abweichungen bis 0,32 Blöcke gleicht nur die Kamera während der Bodenbewegung aus. Ein Loslassen beendet den Ausgleich sofort. Bei einer Kollision suchen Browser und Server die letzte freie Position auf der betroffenen Achse in Schritten von 0,00001 Blöcken.

Der Server sendet alle 100 ms die Position vor den Geländedaten. Ab 8.000 Byte Rückstau wartet die Karte, über 16.000 Byte warten weitere Chunks. Über 95.000 Byte enthält die Nachricht `motion` den eigenen Zustand ohne neue Listen der anderen Spieler und Gegenstände. Über 192.000 Byte pausiert auch dieser Versand. Protokoll 5 bleibt erhalten.

Alle 100 Schritte übergibt das Spiel einen Schnappschuss an `server/autosave.ts`. Die SQLite-Transaktion umfasst Spieler, Erkundung und Baumwachstum. Änderungen im Vordergrund können einen wartenden Schnappschuss entwerten. Der Worker prüft dies unter Schreibsperre. Bei einem Abbruch folgt ein neuer Versuch mit aktuellen Daten. Abmelden, manuelles Speichern und Stoppen schreiben weiterhin synchron.

**F3** zeigt unter anderem die längste Lücke zwischen fortschreitenden Bestätigungen, offene Eingaben, den Sendepuffer und die Spitzen für Tickabstand, Rechenzeit, Versand und Geländeaufbau. Die Generatorzeit schließt die Wartezeit auf den Worker ein. Die Speicherdauer bezieht sich auf den letzten abgeschlossenen Vorgang. „Server während Ping“ zeigt die zeitliche Überlappung mit den Spielschritten. Die reine Internetlaufzeit lässt sich daraus nicht berechnen.

### Vergleich mit 0.2.53

Auf ebenem Boden vier Sekunden mit 4,65 Blöcken pro Sekunde gehen, dann anhalten. Die Simulation verwendete 60 und 240 Bilder pro Sekunde, 50 ms pro Eingabe, 100 ms pro Positionsmeldung und 25 ms Laufzeit pro Richtung. Für jede Bildrate wurden alle möglichen Phasen des 50-ms-Schritts in ganzen Bildern verglichen. Die Zahlen zeigen den größten sichtbaren Rücksprung in Blöcken.

| Situation | 0.2.53 bei 60 FPS | 0.2.53 bei 240 FPS | 0.2.55 bei beiden Bildraten |
| --- | ---: | ---: | ---: |
| 450 ms Pause des Servers | 1,395 | 1,395 | 0 |
| 450 ms gebündelte Eingaben | 1,628 | 1,628 | 0 |
| Wand oder Stamm bei 0 ms Laufzeit | 0,078 | 0,097 | 0 |

Bei der Serverpause fehlte die Bestätigung bis zu 554 ms. Bei 240 FPS blieb die Figur zuvor bis zu 58 Bilder stehen, danach auf freier Strecke kein Bild. Auch bei gleichbleibenden Laufzeiten bis 300 ms für Hin- und Rückweg und bei schwankenden Laufzeiten gab es in der Simulation keine Rücksprünge. Längere Unterbrechungen können weiterhin sichtbare Korrekturen verursachen.

Im lokalen Serververgleich mit Seed 473, 180 Schritten, 41 übertragenen Chunks, fünf ausgelösten Speichervorgängen und künstlichem Sendestau überschritten vorher fünf Schritte 50 ms, beim abschließenden Lauf einer. Die längsten Speicherschritte dauerten 59,9 bzw. 12,4 ms, die längsten Schritte mit Chunkversand 103,9 bzw. 40,3 ms. Bei 100.000 Byte simuliertem Rückstau kamen vorher keine und danach alle vier fälligen Positionsmeldungen an. Die Werte einzelner Läufe hängen von der Auslastung des Rechners ab.

## Änderungen und Messungen für 0.2.37 bis 0.2.53

### Spielzustand und Eingaben

Kontoformat 3 setzt bei der Migration nur `flashes` auf wahr. Die importierten Profile und spätere manuelle Änderungen liegen in `profiles`. Ein Spieler kann mit Index 9 die leeren Hände auswählen. Die tatsächliche zehnte Inventarzelle bleibt Lagerplatz. Die Serverbestätigung `picked` löst pro Stapel einmal den Ton aus. Die Regeneration zählt nur volle zehn Sekunden mit Luft, außerhalb der Schutzzeit und unter maximaler Gesundheit.

Die Oberfläche behält bei Menüwechseln die bestehende Mausbindung. `client/cursor.ts` setzt relative Mausbewegungen in CSS-Koordinaten um. Im Fenstertest mit Firefox und Chromium blieben Tab, E, M, Enter, das Schließen des Chats und der bestätigte Reset ohne erneutes `pointerlockchange`. Bei wirklicher Freigabe ist wieder ein bewusster Klick ins Spiel nötig.

### Gelände und Vegetation

Die Wahl des Oberflächenmaterials berücksichtigt die Höhen benachbarter Spalten, auch über Chunkgrenzen hinweg. Die Höhlenberechnung verwendet weiter die ursprüngliche Maske. Im Feld X −64 bis 63, Z −80 bis 47 zählten trockene 5 × 5 Umgebungen mit höchstens einem Block Höhenunterschied. Bei Seed 473 sank die Zahl freiliegender Felsblöcke bei Generator 2 von 202 auf 4 bei 3.153 Positionen und bei Generator 3 von 855 auf 12 bei 10.789 Positionen. Bei Seeds 13 und 768 fiel der Anteil ebenfalls. Bei der Migrationsprobe an einer Kopie von Lichttal wurden 49 Chunks mit der vorherigen Fassung verglichen. Jede Abweichung betraf den Wechsel von Fels zu Gras.

Generator 4 dreht und verzerrt die Einzugsgebiete seedabhängig. Er variiert Quellen, Seitenarme, Mäander und Flussseen und ergänzt eigenständige Senken. Vorschau, Spiel und Karte verwenden dieselbe Funktion `column`. Auf je 1.024 × 1.024 Blöcken rund um den Ursprung wurden durch Zusammenfassen direkt benachbarter Wasserflächen bei Seed 473 neun größere reine Seeflächen, bei Seed 13 zwölf und bei Seed 768 neun gezählt.

Rotbuchen und Totholz sind Objekte. `server/forest.ts` speichert geänderte Gruppen pro Wurzelchunk in Weltformat 6. Aktive Chunks zählen unabhängig von der Spielerzahl einmal. Wachstumsstände liegen in Millisekunden vor. Das Fällen, die Schnitte und das Entfernen des Stumpfs werden mit der Beute in einer Transaktion gespeichert. Die Werkzeugkennungen 83 und 84 sind für später reserviert. Es gibt keine Bezugsquelle im Spiel. Der Test setzte sie nur in einer isolierten Datenbank ein.

### Wetter und Klang

`shared/climate.ts` beschreibt die Felder für Luftdruck, Wind, Feuchtigkeit, Temperatur, Wolken und Niederschlag. Die Wetteruhr ist von der Kalenderzeit getrennt. Alle fünf Sekunden erhält der Browser zwei zeitlich versetzte Stände für ein 3 × 3 Raster mit 64 Blöcken Abstand und die Frontstärke in acht Himmelsrichtungen. Der Client interpoliert räumlich und zeitlich. Nässe und Schnee werden aus der jüngeren Wettergeschichte angenähert. Die Schneeschicht hat keine Kollision. `client/music.ts` enthält 30 Partituren für neun Situationen. Der Browser synthetisiert die einzelnen Takte zur Laufzeit. Talregen, Plopp und Tss verwenden die ausgewählten Aufnahmen.

In einer Simulation über je acht Tage mit fünf Minuten Abtastabstand an drei Positionen für jeweils drei Seeds war der Sommer am häufigsten klar, im Herbst gab es am meisten Nebel und im Winter am häufigsten Schnee. Die mittlere Episode im Sinne des Medians dauerte bei Regen 20 bis 30 Minuten, bei Gewittern 15 bis 25 Minuten und bei winterlichem Schneefall 45 Minuten. Die geplanten Zeitbereiche sind Richtwerte. Bedeckung und einzelne Stürme waren teils kürzer, seltene Schneestürme im Herbst länger.

Messung in Firefox mit Software-WebGL, Seed 473, Generator 2, Baumgruppe bei X 0,5 und Z −59,5, Sichtweite 4, 712 × 400 Pixel. Die kurze Messung im virtuellen Bildschirm zeigt den Aufwand dieser Testumgebung. Die Bildzeiten schwankten stark unter paralleler Last. Die Serverwerte stammen aus je 100 Berechnungen eines Wetterpakets. Die Übertragungsmenge umfasst nur die zusätzlichen Wetterdaten.

| Wetter | Median je Bild | Dreiecke | Server je Paket | Nutzdaten pro Spieler |
| --- | ---: | ---: | ---: | ---: |
| Sonnig | 170 ms | 116.370 | 1,28 ms | 197 B/s |
| Gewitter | 186 ms | 112.872 | 0,37 ms | 197 B/s |
| Schneesturm | 187 ms | 118.550 | 0,33 ms | 182 B/s |


## Änderungen und Messungen für 0.2.32 bis 0.2.36

### Karte und Konten

`server/atlas.ts` prüft alle fünf Simulationsschritte die eigene, vom Server bestätigte Position. Bei einem Wechsel des Bodenfelds setzt der Server die Bits im Kreis mit Radius 24. Vorladen, Kamerabewegungen und fremde Spielpositionen spielen dabei keine Rolle. Ein Teleport verbindet die Standorte nicht. Ein angebrochener Bereich von 32 × 32 Blöcken benötigt 128 Byte Nutzdaten. Der Server speichert geänderte Kacheln alle fünf Sekunden und beim Verlassen in `exploration` der Welt. Beim bestätigten Reset löscht er sie in derselben Transaktion wie den bisherigen Charakterstand. Nach einem Tod bleiben sie erhalten.

Die offene Karte übermittelt den sichtbaren Ausschnitt mit höchstens 16 × 16 Kacheln. Der Server sendet beim Verschieben nur neu sichtbare bekannte Kacheln und Änderungen. Das Positionspaket enthält bei Änderungen maximal viermal pro Sekunde die Namen und gerundeten Standorte der übrigen aktiven Figuren dieser Welt. Der 65-Block-Umkreis der 3D-Ansicht bleibt unverändert. `client/map.ts` berechnet für freigegebene Felder Farben aus dem zur Welt gehörigen Höhenprofil, ohne 3D-Chunks anzufordern. Die Übersicht zeigt das generierte Gelände. Spielerbauten und nachträgliche Erdarbeiten sind darin nicht eingezeichnet.

Dauerhafter Fortschritt gehört in den serverseitigen Weltstand. Persönliche Optionen liegen dagegen in `profiles` der Kontendatenbank. `shared/preferences.ts` begrenzt Werte und löst Tastenkonflikte auf. Fehlt das Profil beim Einstieg, übernimmt der Browser einmalig `r4.settings`, `r4.hints` und `r4.volume` und entfernt die Altwerte nach Bestätigung. Bestehende Kontowerte haben Vorrang. `r4.rejoin` dient nur dem erneuten Verbindungsaufbau.

### Gelände

Generator 3 dämpft Höhenwellen in Ebenen und bündelt Gebirgskämme über ein weiches, großräumiges Rauschfeld. Die automatische Suche prüft zuerst die Umgebung bis 16 Blöcke Abstand, dann kleinere Flächen. Bei manueller Wahl gilt die bisherige Platzprüfung. Generator 2 behält die ursprüngliche Berechnung. Für vier Seeds waren 48 verglichene Chunks der bisherigen Welten blockweise identisch mit 0.2.31.

Die Tabelle zählt vollständig trockene Felder am Chunkraster mit höchstens einem Block Höhenunterschied. Messbereich für beide Achsen von −256 bis 255, Skalierung 1, Meereshöhe 29. Die letzte Spalte zeigt die höchste Geländespalte. Die Stichprobe bezieht sich auf das Höhenprofil vor Höhlen und Spieleränderungen.

| Seed | 16 × 16 vorher → jetzt | 32 × 32 vorher → jetzt | Gipfel vorher → jetzt |
| --- | --- | --- | --- |
| 473 | 351 → 662 von 917 | 32 → 123 von 211 | 73 → 67 |
| 42 | 232 → 542 von 910 | 21 → 87 von 205 | 71 → 71 |
| 1287 | 152 → 620 von 910 | 6 → 119 von 209 | 76 → 68 |
| 8201 | 205 → 382 von 922 | 14 → 61 von 209 | 76 → 74 |

Bei Seed 473 stieg der Anteil im Startgebiet X −64 bis 63 und Z −80 bis 47 von 2 auf 27 der 38 trockenen 16 × 16 Felder. Auf 800 × 480 Blöcken sank die längste gerade Stufe von mindestens zwei Blöcken zwischen Grasflächen von 17 auf 11. Die 18.215 Wasserfelder oberhalb des Meeresspiegels blieben eingefasst. 24 Kombinationen von Seed, Maßstab und Meereshöhe lieferten reproduzierbare Startplätze auf Grass-Blöcken.

### Darstellung

Der Gelände-Worker gruppiert freiliegende Flächen unter Überhängen nach Höhe. Die Szene prüft, welche Öffnungen die Kamera sehen kann, und projiziert deren Unterkanten bis zur gegenüberliegenden Chunkseite. Bei einem Abstieg unter eine Decke stehen alle Tiefen direkt zur Verfügung. Am künstlichen Überhang bis Y 60 war der Boden bei X 12, Y 40, Z 8 wieder sichtbar. Je drei Ansichten dieses Falls und des natürlichen Schachts bei X −15, Z 5 in Lichttal stimmten in beiden Grafikprofilen pixelgenau mit der vollständigen Darstellung überein.

Die Hand holt nach rechts oben aus. Nach 56 % des jeweiligen Schlagzyklus treffen Abwärtsbewegung, Rissstufe, Partikel und Kontaktgeräusch zusammen. Bei abgeschalteten bewegten Details beträgt der Ausschlag 13 %. Abbaudauer und Reichweite bestimmt weiterhin der Server.

### Wildgras im Vergleich

Auf trockenen, frei liegenden Grass-Blöcken verteilen sich bis zu 25 versetzte Wurzeln. Etwa 8 % entfallen abhängig vom Seed. Jedes Blatt besteht aus einem Dreieck mit ortsfester Wurzel, kameraseitigem Fuß und windbewegter Spitze. Die hohe Stufe verwendet 7, 4 und 2 Halme mit Übergängen bei 6 und 13 Blöcken und Ausblenden bis 25. Die geringe Stufe beginnt mit 5 Halmen und blendet bis 15 aus. Drei Instanzpuffer reservieren zusammen rund 1,22 MiB. In der Referenzansicht lagen rund 233 KiB an sichtbaren Wurzeldaten vor. Die Trefferprüfung bleibt beim Bodenblock.

Firefox mit WebGL 2 und Software-Rendering, Seed 473, Generator 2, X 0,5, Y 41, Z −59,5, Blickwinkel 3,26 und −0,39. Bei 960 × 540 beträgt die interne Auflösung der kleinen Stufe 816 × 459. Je 8 Aufwärmbilder und 24 Bildintervalle, ohne HUD. Beim Schwenk bewegt sich die Kamera pro Bild um 0,12 Blöcke und schwenkt um bis zu 1,6 Radiant. Dreiecke und Aufrufe stammen aus dem letzten Bild.

| Sichtweite und Szene | Grasdreiecke | Gesamt | Zeichenaufrufe | Median ms | P95 ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| 2, Stand 0.2.31 | 9.466 | 59.966 | 29 | 34,3 | 245,6 |
| 2, Stand 0.2.36 | 14.428 | 43.128 | 32 | 101,7 | 186,1 |
| 2, Schwenk 0.2.31 | 4.712 | 60.448 | 33 | 34,5 | 101,7 |
| 2, Schwenk 0.2.36 | 6.363 | 36.665 | 35 | 67,8 | 168,9 |
| 4, Stand 0.2.31 | 22.688 | 112.688 | 62 | 79,0 | 167,4 |
| 4, Stand 0.2.36 | 31.208 | 112.144 | 69 | 169,5 | 956,8 |
| 4, Schwenk 0.2.31 | 10.958 | 91.996 | 61 | 34,6 | 135,4 |
| 4, Schwenk 0.2.36 | 15.049 | 73.023 | 69 | 84,2 | 176,5 |
| 4, Vorschau Wildgras | 90.698 | 177.856 | 58 | 115,0 | 193,0 |
| 4, Vorschau Einzelhalme | 30.886 | 118.044 | 58 | 67,5 | 135,0 |

Die beiden Vorschauwerte stammen aus dem früheren Variantenvergleich mit je vier Durchläufen und synchroner Pixelrücklese. Die Zeiten sind daher nur innerhalb der jeweiligen Messreihe vergleichbar. Die neue Referenzansicht benötigt rund 66 % weniger Grasdreiecke als die ursprüngliche Wildgras-Vorschau und rund 38 % mehr als 0.2.31. Das Auslassen verdeckter Höhlenflächen und rückwärtiger Außenwände senkt die gesamte Dreieckszahl. Die dichtere Vegetation überdeckt viele Pixel mehrfach. Im Softwarebetrieb stiegen die Bildzeiten deutlich, mit starken Ausreißern. Eine Messung auf einer Hardware-GPU steht aus.

## Änderungen und Messungen für 0.2.31

### Gelände und Licht

Generator 2 berechnet Landhöhen aus versetzten Rauschfeldern und verschieden großen Hügeln. Die Lage der Wasserscheiden und der Verlauf der Täler variieren über die Welt. Die Gewässer erhalten ein zum Meer abfallendes Profil mit ebenen Seen. Der gerundete Wasserstand beeinflusst nur das Gewässer, während Ufer und umliegendes Land kontinuierlich ineinander übergehen. Die Vorschau und alle Worker verwenden dieselbe Funktion `column`. Chunk-Ecken erhalten die vier diagonalen Nachbarspalten separat. Beim Ändern eines Eckblocks aktualisiert der Browser auch den diagonal benachbarten Chunk.

Bei Seed 473, Skalierung 1 und Meereshöhe 29 wurden die Spalten X −400 bis 399 und Z −240 bis 239 ausgewertet. Für die Zählung müssen beide Spalten trockene Grasflächen laut `column` sein und mindestens zwei Blöcke Höhenunterschied haben. Die längste gerade Folge fiel von 212 auf 17, die Anzahl der Folgen ab 16 von 32 auf 4. Zwischen Z −152 und −151 bei X −215 bis −100 sowie Z −69 und −68 bei X 169 bis 230 blieben keine derartigen Stufen. Natürliche Steilhänge bleiben möglich. In einer Stichprobe von 120 Chunks lag der Median der seriellen Erzeugungszeit bei 2,9 bzw. 2,8 ms. Das 95. Perzentil lag bei 6,4 bzw. 11,3 ms. Je acht Seeds bei drei Maßstäben ergaben sichere, reproduzierbare Startplätze.

### Bewegung

`MovementClock` quittiert vollständig verarbeitete Zeitabschnitte. Bei zu großem Rückstau (über 350 ms oder 64 Eingaben) verwirft der Server den alten Schub und bestätigt die neue Grenze. Bleibt die Bestätigung stehen, begrenzt der Browser die weitere Vorhersage auf 350 ms. Die Blickrichtung bleibt unabhängig. F3 zeigt Ping, Serverzeit pro Schritt, längstes Bild und Positionskorrektur.

Bei 2,6 s Geradeauslauf, 50 ms pro Eingabe und Server-Schritt, 100 ms pro Status und 100 ms Laufzeit je Richtung kamen die Pakete ab Sekunde 1,5 gesammelt 200 ms später an. Der Rücksprung sank von 0,465 auf 0 Blöcke. Der Weg betrug wieder 12,09 Blöcke. Bei einem simulierten 900-ms-Stau blieb eine Korrektur von 1,86 Blöcken gegenüber früher 3,255. Dabei entfällt die Bewegung während der Unterbrechung.

### Gras und Wetter

`client/mesh-worker.ts` verteilt Wurzeln nur auf freien Grass-Blöcken. `client/meadow.ts` überträgt sichtbare Gruppen in drei wiederverwendbare Instanzpuffer. Gebogene Streifen gehen mit der Entfernung in breitere Dreiecke und schließlich in die Bodenstruktur über. Wind und Böen bewegen die Spitzen im Vertex-Shader. Für Regen werden gestreckte Flächen an der Fallrichtung ausgerichtet. Die Einschläge auf Wasser entstehen in Weltkoordinaten, die benachbarten Bereiche überlappen sich. Schnee verwendet dieselben Instanzen mit runder Silhouette.

Firefox mit Software-Rendering, 960 × 540, bei Sichtweite 2 intern 816 × 459. Jeweils 8 Aufwärmbilder und 24 Bildintervalle, Mittag mit Bewölkung, gleiche Kameras ohne HUD. Die Pfeile vergleichen ausgeblendete und sichtbare Grasgeometrie bei gleicher Vorbereitung der Instanzen. Start und Ufer liegen bei X/Z 9/−13 und 35/−11, A bis C an den bisherigen Messpunkten mit dem neuen Gelände. Auf der Ebene bewegt sich die Kamera im Sprint mit Schwenks über eine Chunkgrenze. Die letzten Spalten zeigen die Speichergröße der geladenen Wurzelwerte und der aktuell sichtbaren Instanzdaten in KiB. Die drei Puffer reservieren zusammen rund 433 KiB im Client und entsprechenden Platz auf der GPU.

| Sichtweite | Szene | Median ms | P95 ms | Zeichenaufrufe | Dreiecke | Wurzeln | Sichtbar |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 2 | Start | 84,9 → 50,9 | 397,8 → 102,1 | 72 → 75 | 85798 → 92848 | 246 | 40 |
| 2 | Ufer | 50,2 → 50,8 | 239,9 → 118,6 | 53 → 56 | 72328 → 79108 | 329 | 29 |
| 2 | Route A | 34,0 → 34,2 | 84,3 → 135,6 | 47 → 50 | 60166 → 66384 | 259 | 28 |
| 2 | Route B | 34,2 → 34,6 | 68,6 → 246,8 | 48 → 51 | 61582 → 65538 | 307 | 17 |
| 2 | Route C | 56,3 → 67,2 | 84,7 → 152,5 | 96 → 99 | 124078 → 128160 | 258 | 19 |
| 4 | Start | 50,9 → 67,5 | 117,9 → 239,6 | 72 → 75 | 85798 → 105048 | 246 | 103 |
| 4 | Ufer | 34,1 → 56,9 | 104,0 → 281,6 | 53 → 56 | 72328 → 89814 | 329 | 80 |
| 4 | Route A | 84,7 → 84,3 | 216,3 → 121,6 | 47 → 50 | 60166 → 76158 | 259 | 63 |
| 4 | Route B | 34,2 → 67,8 | 160,8 → 151,7 | 48 → 51 | 61582 → 72544 | 307 | 32 |
| 4 | Route C | 67,1 → 84,7 | 102,6 → 275,2 | 96 → 99 | 124078 → 134168 | 258 | 55 |
| 2 | Ebene in Bewegung | 17,2 → 17,6 | 34,3 → 51,1 | 31 → 34 | 23486 → 34356 | 598 | 56 |
| 4 | Ebene in Bewegung | 33,3 → 50,5 | 67,8 → 101,3 | 31 → 34 | 23486 → 50520 | 598 | 126 |

Auf der bewegten Ebene in Sichtweite 4 reduzierte das Aussortieren vor dem Zeichnen die Dreieckszahl gegenüber dem ersten Grasentwurf von 283.518 auf 50.520. Die Messreihen sind kurz und die Serverlast schwankt. Die Bildzeiten sind keine Prognose für einen Desktop mit eigener GPU.

### Vergleich von 0.2.18 und 0.2.26

Beide Renderer erhielten identische Geländedaten ohne Vegetation für Seed 473, denselben Kamerastand, dieselbe Tageszeit und dasselbe Wetter. Firefox mit Software-Rendering, Fenster 1280 × 720, Sichtfeld 73°, ohne Hände und HUD. Je Ansicht 15 Aufwärmbilder und 40 Bildintervalle über `requestAnimationFrame`. Die Tabelle zeigt den oberen Median und das 95. Perzentil der Bildzeiten in Millisekunden. Die Anzahl der Zeichenaufrufe blieb pro Ansicht gleich.

| Sichtweite | Standort | Median vorher → nachher | 95. Perzentil vorher → nachher | Zeichenaufrufe |
| --- | --- | ---: | ---: | ---: |
| 2 | Einstieg | 34,3 → 34,3 | 90,8 → 84,7 | 29 |
| 2 | Flussufer | 34,1 → 33,9 | 67,8 → 67,8 | 27 |
| 2 | Aussicht | 34,0 → 33,9 | 68,5 → 50,9 | 46 |
| 4 | Einstieg | 51,6 → 50,9 | 101,9 → 118,7 | 54 |
| 4 | Flussufer | 68,4 → 51,0 | 200,3 → 101,6 | 54 |
| 4 | Aussicht | 51,3 → 51,2 | 85,0 → 152,6 | 86 |

Bei Sichtweite 2 lag die interne Auflösung bei 1088 × 612, bei Sichtweite 4 bei 1280 × 720. Am Einstieg wurden zusätzlich Abend, Nacht und Gewitter verglichen. Die längeren Einzelbilder am Einstieg und an der Aussicht bei Sichtweite 4 sind bei der kurzen Reihe und der schwankenden Serverlast nur eingeschränkt aussagekräftig. Messungen auf einer Hardware-GPU liegen nicht vor.

## Historische Messroute für Lichttal

Die folgenden Messungen stammen aus einer früheren Testwelt mit Seed 473, Generator 1, Maßstab 1 und Wasserlinie 29. Für aktuelle Bewegungstests gilt der [Vergleich mit 0.2.53](#vergleich-mit-0253). Mit **F3** die Messwerte einblenden. Bei 1920 × 1080, Sichtweite 4 und 100 Prozent 3D-Auflösung nach dem Laden erst stillstehen und dann die folgenden Punkte anlaufen. Koordinaten beziehen sich auf X und Z. Für eine Wiederholung dieser historischen Route ist eine Spielversion mit Generator 1 erforderlich.

| Abschnitt | X | Z | Worauf achten |
| --- | ---: | ---: | --- |
| Einstieg | 2 | −33 | Zeit bis zur ersten Bewegung, sichtbarer Himmel |
| Hügelland | 9 | −44 | Gelände, Schatten, neue Abschnitte beim Drehen |
| Höhlenrand | 2 | −30 | Etwa drei Blöcke tiefer beginnt der Einschnitt. Licht mitnehmen und einen Rückweg bauen. |
| Flussufer | 19 | −38 | Vor dem Einstieg ins Wasser Blick auf das andere Ufer, dann die Unterwassersicht prüfen. |
| Aussicht westlich des Starts | −20 | −33 | Blick zurück zum Flusstal |

Die Anzeige zeigt Bilder pro Sekunde, längstes Einzelbild im Messintervall, Anzahl der Abschnitte, eingehende Nachrichtengröße vor WebSocket-Kompression, letzte gemeldete Simulationsdauer, Dreiecke, Zeichenaufrufe, interne Bildauflösung, Geometrien und belegten Platz der Blockfelder. Der letzte Wert umfasst nur die entpackten Blöcke. Das Panel ergänzt Server-RAM, Größe der Welt einschließlich SQLite-Journal und Speicherdauer.

In zwei kurzen Messläufen mit jeweils acht automatisierten Spielverbindungen gab es keine Abbrüche. Bei 20 Simulationsschritten pro Sekunde sendet der Server jeden zweiten Schritt. Am beobachteten Client kamen in 20 Sekunden im ersten Durchlauf 196 und im zweiten Durchlauf 193 Meldungen an. Das 95. Perzentil der gemeldeten Schrittdauern lag bei 3,75 ms und 2,83 ms. Die Messung erfasst weder die komplette Netzlaufzeit noch die Bildrate des Browsers.

Im gemeinsamen Probelauf spielten Firefox 162 und Chromium 160 mit zwei Konten über HTTPS und WSS. Auf der vorbereiteten Baufläche wurden Beeren geerntet, Holz abgebaut, Werkbänke und Werkzeuge hergestellt und eine Hütte mit geneigtem Dach gebaut. Die Testuhr lieferte Regen und dieselbe Perspektive bei Tag und Nacht. Inventare und Bauwerk waren nach Wartungsnachricht und Neustart erhalten.

Der Linux-Testserver stellt sechs virtuelle CPU-Kerne auf AMD EPYC und keine Hardware-Grafikbeschleunigung bereit. An der Testhütte bei Regen erreichte Firefox mit Software-Rendering und mittlerer Sichtweite 6–11 FPS bei 1920 × 1080 und bis zu 17 FPS bei halbierter 3D-Auflösung. Beim erneuten Test am Einstieg in Lichttal mit 1920 × 1080 und Sichtweite 4 lagen neun Stichproben zwischen 5 und 13 FPS. Dabei zeigte die Testuhr den Frühling und den Herbst bei Tag sowie eine Herbstnacht. Für das Ziel von 30 FPS bei nativen 1080p auf einem Desktop mit Grafikkarte liegt für 0.1.X kein Messwert vor.

## Historischer Wiesenvergleich vor 0.2.26

Der Gelände-Worker fügt die Pflanzen aus `client/meadow.ts` direkt in die Geometrie des jeweiligen Gebiets ein. In mittlerer Entfernung vereinfacht er Halme und Blüten und reduziert die Dichte des Ziergrases. Die Windbewegung entsteht im Vertex-Shader. Die Textur für die Risse beim Abbau wird nur im betroffenen Gebiet ausgewertet. Spielstände, Blocknummern und Generator bleiben kompatibel.

Für den Vergleich beider Versionen stand die Figur in Lichttal bei X 12,5, Y 42 und Z −13,5 mit Blick nach Norden. Bei 73° Sichtfeld betrug die Neigung für die Nahansicht −0,60 und für die Fernansicht −0,12 Radiant. Beide Versionen zeichneten dieselben Geländeabschnitte zur gleichen Spielzeit. Das Fenster in Firefox war 1280 × 720 Pixel groß. Hände und Bedienoberfläche blieben beim Vergleich der Landschaft ausgeblendet.

| Sichtweite und Blick | Interne Auflösung | Dreiecke 0.1.X → 0.2.X | Zeichenaufrufe je Version | Bildzeit 0.1.X → 0.2.X |
| --- | --- | ---: | ---: | ---: |
| 2, nah | 1088 × 612 | 69 894 → 62 332 | 19 | 73 → 94 ms |
| 2, fern | 1088 × 612 | 63 630 → 56 068 | 17 | 69 → 57,5 ms |
| 4, nah | 1280 × 720 | 130 674 → 124 106 | 42 | 114 → 86,5 ms |
| 4, fern | 1280 × 720 | 132 788 → 126 220 | 44 | 97 → 124,5 ms |

Die Zeiten sind Mediane aus jeweils 40 Bildern nach acht Aufwärmbildern. Beide Versionen liefen abwechselnd im selben Browser. Das Auslesen eines Pixels nach jedem Bild stellte sicher, dass WebGL die Zeichnung abgeschlossen hatte. Die vier Ansichten benötigen rund 5 bis 12 Prozent weniger Dreiecke bei gleicher Zahl von Zeichenaufrufen. Auf dem Testserver mit Software-Rendering schwankten die Zeiten stark. Zwei Ansichten waren schneller, zwei langsamer. Eine Aussage zur Bildrate auf einer Desktop-Grafikkarte erfordert eine Messung auf entsprechender Hardware.
