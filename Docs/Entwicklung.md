# Humanoids entwickeln

Für das Spiel ab 0.4 gehören das Godot-Projekt, der Rust-Server und die lokale Python-Verwaltung zusammen. Drei Exporte teilen sich Szenen, Daten und Grafik. Das Spiel läuft mit dem Compatibility-Renderer. Der reguläre Browserexport nutzt WebGL 2 und einen einzelnen Thread. Auf dem PC übernimmt ein Worker-Pool den Geländeaufbau. Alle Clients sprechen dasselbe [WebSocket-Protokoll](Protokoll.md). Der Server entscheidet über Bewegung, Sichtbereich, Aktionen und Speichern.

| Ort | Inhalt |
| --- | --- |
| `Source/godot/` | Spiel, Anmeldung, Oberfläche, Ton und Weltanzeige |
| `Source/contracts/` | Gemeinsame Definitionen für Katalog, Protokoll, Griffpunkte und Einstellungen |
| `Source/rust/` | Unabhängiger Linux-Server, Simulation, SQLite, Konten und Steuerung |
| `Source/panel/` | Python 3.13, FastAPI, Jinja und HTTPX für die [Humanoids Administration](Verwaltung.md) |
| `Source/launcher/` | Rust-Programm mit eigener Versionsnummer für Windows und Linux |
| `Source/next/` | Exporte, Messwege, Startseite und Paketwerkzeuge |
| `Source/deploy/` | Systemd, Polkit und Caddy für den [Betrieb](Betrieb.md) |

Die älteren TypeScript-Quellen dienen als Vergleich und liefern weiterhin Ressourcen. Für eine Rückkehr zu 0.3.29 den [damaligen Gesamtstand](Entwicklung-0.3.md) verwenden. Der ausführliche [Entwicklungsbericht](Neubau.md) enthält Messwerte und die Schritte des Umbaus.

## Lokale Arbeitsumgebung

Alle Beispiele beginnen im Projektstamm. Der Buildhost braucht Python 3.13, Git, Rust 1.100 mit Cargo, eine C-Werkzeugkette und MinGW-w64 für den Windows-Helfer. Der festgelegte Linux-Editor von Godot 4.8 und die zugehörigen Exportvorlagen lassen sich ohne Desktop installieren. Lokale Daten, Zertifikate, Wine-Profil und Spieltests bleiben unter `Temp/`. Das produktive Datenverzeichnis bleibt unberührt.

~~~bash
mkdir -p Temp/v04
export TMPDIR="$PWD/Temp/v04"
export CARGO_TARGET_DIR="$PWD/Temp/v04/target"
cargo build --manifest-path Source/rust/Cargo.toml --release --locked
python3 Source/next/godot_tools.py
export GODOT="$PWD/Temp/v04/tools/godot"
export MINGW_CC=x86_64-w64-mingw32-gcc-posix
HOME="$PWD/Temp/v04/home" python3 Source/next/export.py
~~~

`export.py` prüft die Engine und übernimmt `Source/VERSION` beim Export in eine temporäre Kopie. Einzelne Ziele heißen `Web`, `Linux` und `Windows`. Die Ergebnisse liegen unter `Temp/v04/build/{web,linux,windows}`. Für die reguläre Veröffentlichung gelten zusätzlich die [Paket- und Signierschritte](Desktop.md). Die Auswahl `--party`, `--reference` oder `--valley` ist für die Entwicklung bestimmt.

### Eigene Daten und eigenes Spielkonto

Für die erste lokale Welt eine neue Ablage erzeugen. Den Pfad für spätere Starts aufbewahren. Im Spiel direkt ein eigenes Testkonto registrieren.

~~~bash
umask 077
export HUMANOIDS_DATA="$(mktemp -d "$PWD/Temp/v04/lokal-XXXXXXXX")"
server="$CARGO_TARGET_DIR/release/humanoids-server"
"$server" world-new Testtal 13 1 28
printf '%s\n' "$HUMANOIDS_DATA"
~~~

Der Befehl für die Welt erwartet Name, Seed, Maßstab und Meeresspiegel. Optional folgen die ganzzahligen X- und Z-Koordinaten einer geprüften Startfläche. `world-info` zeigt die gewählte Welt. Für folgende Starts dieselbe Ablage und dieselbe Binärdatei verwenden. Das Spiel allein starten und zum Beenden Strg+C drücken.

~~~bash
export HUMANOIDS_BIND=127.0.0.1:18471 GAME_ORIGIN=https://127.0.0.1:18444 TRUST_LOCAL_PROXY=1
"$server"
~~~

In einem zweiten Terminal Caddy im Projektstamm starten. Den regulären Export ohne den privaten Veröffentlichungsordner als Dokumentenstamm verwenden.

~~~bash
export XDG_DATA_HOME="$PWD/Temp/v04/caddy/data" XDG_CONFIG_HOME="$PWD/Temp/v04/caddy/config"
export HUMANOIDS_WEB="$PWD/Temp/v04/build/web"
/opt/humanoids/caddy run --config Source/next/Caddyfile --adapter caddyfile
~~~

Die lokale Seite liegt unter [https://127.0.0.1:18444](https://127.0.0.1:18444). Der Browser braucht ein eigenes Testprofil mit Vertrauen in die lokale Caddy-CA. Das Zertifikat befindet sich unter `Temp/v04/caddy/data/caddy/pki/authorities/local/root.crt`. Der Desktop-Parameter `--local-ca` legt zugleich die Zieladresse auf diesen lokalen HTTPS-Dienst fest. Damit funktionieren auch WSS und ein lokaler Test des Anmeldefensters.

~~~bash
ca="$PWD/Temp/v04/caddy/data/caddy/pki/authorities/local/root.crt"
export HOME="$PWD/Temp/v04/home" WINEPREFIX="$PWD/Temp/v04/wine"
Temp/v04/build/linux/Humanoids.x86_64 -- --local-ca="$ca"
wine Temp/v04/build/windows/Humanoids.exe -- --local-ca="$(winepath -w "$ca")"
~~~

Für die Prüfung der Windows-EXE verwenden wir dauerhaft Wine. Auf einem Server ohne Desktop kann Xvfb mit deaktiviertem TCP-Zugriff und Mesa ein echtes Fenster bereitstellen. `--audio-driver Dummy` vor dem zweiten `--` eignet sich für lautlose Proben. Der reine Headless-Modus des Editors reicht zum Importieren und Exportieren. Die Abnahme von WebGL, Textausgabe, Bedienung und Treiberverhalten braucht eine gerenderte Szene.

Für die Updateprobe den bisherigen Stand über den Launcher installieren und starten. Nach dem ersten Bild das Spiel mit Alt+F4 schließen und das Prozessende abwarten. Dann den installierten Launcher mit demselben Wine-Präfix erneut öffnen und das Update einspielen. Bei der Probe von 0.4.43 auf 0.4.44 bestätigten beide Versionen ihren ersten Bildaufbau. Nach erzwungenem Abbruch der lokalen Proot-Umgebung konnte Wine einmal `ntdll.dll` nicht laden. Der vollständige Durchlauf mit regulärem Schließen gelang ohne Neustart von Wine. Ein nativer Windows-Lauf war nicht Teil dieser Prüfung.

## Wiesen und Rotbuchen

Das Gras verwendet in der Nähe 25 Büschel mit je fünf Halmen, bei einer internen Auflösung unter 80 Prozent neun mit je vier. Drei gemeinsam genutzte Geometrien behalten dieselben Wurzeln. Der Shader blendet die zusätzlichen Halme vor dem Wechsel der Geometrie aus. Der Grasregler bestimmt die Reichweite. An Totholz und Setzlingen bleiben die Nachbarflächen niedriger, auch am Chunkrand.

Die sechs Rotbuchen, zwei Wachstumsstufen, drei Totholzformen und Schnittflächen stammen aus `Source/client/botany.js`. Die fertigen Modelle und Texturen liegen in `Source/godot/world/woods/`. Nur nach Änderungen an den Vorlagen ist `node Source/next/botany.mjs` nötig. Dazu die Node-Abhängigkeiten unter `Source/` und Playwright mit Chromium unter `Temp/` wie für die Messstrecke bereitstellen. Die Importvorgaben neben den Dateien behalten.

Der Konverter erhält die Verzweigungen und die Farbverläufe der früheren Modelle. Er vereinfacht entfernte Geometrie und erzeugt kleinere, geschlossene Blattsilhouetten für den Schattenwurf. `woodland.gd` gruppiert die sichtbaren Instanzen je Modell und Detailstufe. Bei Änderungen am Modellformat auch die Texturwahl in `woodland.gdshader` und `canopy_shadow.gdshader` berücksichtigen. Wachstumszeiten, Treffflächen und die fünf Stammabschnitte folgen weiter dem gemeinsamen Katalog. Auch gefällte Abschnitte im Nachbarchunk gehören zum Ursprungsbaum.

## Messwege und Abnahme

- In derselben lokalen Welt drei Konten und danach ein Konto nacheinander auf allen Plattformen verwenden. Sammeln, Herstellen, Weltwechsel, Wiederbeitritt, Tabwechsel und Verbindungsabbruch mit F3 und `GET /api/status` beobachten. Dabei auf Tickspitzen, Warteschlangen, verworfene Schritte und den bestätigten Speicherstand achten.
- Für den Landschaftsvergleich im Projektstamm `cargo run --manifest-path Source/rust/Cargo.toml --locked --release --example valley > Temp/v04/valley.json` ausführen. Anschließend wie oben mit `--valley` exportieren. Der Linux-Testclient unter `build/valley/linux/` nimmt hinter `--` die Optionen `--set=travel --radius=4 --output=/absoluter/Pfad/unter/Temp` an. Das Ausgabeverzeichnis vorher anlegen. Die Route wiederholt Wiese, Fluss, Wald, Höhle und Hütte. Der [Messbericht](Neubau.md) beschreibt die Profile, die Browserproben und die frühere Referenzstrecke.
- Die Netzwerkprobe von 0.4.42 wechselte zwischen Radius 2, 6 und 4. Ein zweiter Client las rund neun Sekunden lang keine Frames. Bei 580 Eingaben und gut 92 Blöcken Luftlinie wurden 190 Chunks empfangen und 121 entladen. Es gab keine verworfenen Simulationsschritte und keinen Überlauf. 150 Bewegungsfälle mit Verzögerung, Hindernissen und Pausen liefen ohne Rückwärtssprung durch. Die lokale Bildroute beendete 16 Ansichten mit 69 geladenen und 336 entladenen Chunks. Software-Rendering auf dem Host erlaubt keine Aussage über 60 Bilder pro Sekunde auf einer echten GPU.

### Messwerte für 0.5.4

Die Messstrecke lief in Chromium bei 960 × 540 mit WebGL 2 und SwiftShader. Gleiche Kamera und Beleuchtung an allen fünf Stellen. Die Tabelle zeigt den Median je Bild in Millisekunden und den höchsten gemeldeten Speicherwert des Rendererprozesses auf der Strecke. Kleinere Werte sind besser. Die Messung mit Softwaregrafik erlaubt keine Aussage zur Bildrate einer bestimmten Grafikkarte.

| Webclient | Wiese | Fenster | Ufer | Wald | Höhle | Speicher |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 0.4.44 Standard | 303 | 430 | 376 | 505 | 365 | 396,8 MiB |
| 0.5.4 Standard | 446 | 628 | 542 | 1142 | 631 | 405,3 MiB |
| 0.4.44 Sparsam | 91 | 117 | 94 | 180 | 166 | 396,0 MiB |
| 0.5.4 Sparsam | 71 | 127 | 100 | 221 | 145 | 408,5 MiB |

Die Blattgruppen mit ihren Lichtlücken kosten vor allem im dichten Wald Bildzeit. Standard behält die feinen Zweige bis 18 Blöcke. Sparsam verwendet die gröberen Modelle früher und zeichnet weniger Gras. Die getrennte Schattengeometrie vereinfacht beide Profile. Die Vergleichsbilder der Linux-Ausgabe und der Windows-EXE unter Wine zeigen dieselben Baumformen. Für langsamere Geräte empfiehlt sich Sparsam.

Im separaten Wechselversuch mit 165 ms künstlich verzögertem Rückweg sank die Zeit vom Eingang in Godot bis zum Zeichenende in zwei Serien von 519 und 534 auf 10 und 9 ms im Median. Der Beitritt dauerte auf dem Testhost bis zur Spielbereitschaft 2,93 statt 2,17 Sekunden. Nach dem Beitritt erschien die erste Hand früher. Die Messung enthält weder die Zeit vor der Eingabeverarbeitung noch die Ausgabe am Monitor.

## Spielversion

`node Source/next/set-version.mjs <Unterversion>` mit der konkreten Spielversion hält `Source/VERSION`, Node-Metadaten und Serverpaket zusammen. Die Launcher-Version bleibt unabhängig. Die abgeschlossene Unterversion muss auf dem aktuellen Branch bestätigt sein, bevor das nächste Paket entsteht. Beim Anlegen einer leeren Roadmap bleibt die zuletzt abgeschlossene Spielversion erhalten.

Der [Desktop-Paketbau](../Source/next/desktop.py) verlangt drei dezimale Versionsbestandteile ohne führende Nullen und den exakt passenden Git-Tag. Beim [Lesen von Sicherungen](../Source/rust/src/storage/backup.rs) vergleicht der Server alle drei Zahlen der Reihe nach. Er akzeptiert das bekannte Format und Schema ab 0.4.0 bis einschließlich der laufenden Version. Mit 0.5.4 wurden die vollständige Rücksicherung und die einzelne Welt aus 0.4.44 und 0.5.4 auf getrennten Daten geprüft.

## Roadmap-Archiv

| Version | Inhalt |
| --- | --- |
| [0.6.X](Changelogs/V0.6.X.txt) | 33 abgeschlossene Unterversionen und 130 erledigte Aufgaben. [Waldwacht, Treffer beim Abbau, Fichten, Kohle und Lagerfeuer](Neues-0.6.19.md), [Flachs und Angeln](Neues-0.6.30.md) und [Browserbeitritt](Neues-0.6.31.md). Den Abschluss bilden [Flachsernte und Angelanimationen in 0.6.33](Neues-0.6.33.md). |
| [0.5.X „Flüssige Itemwechsel, dichtere Wiesen und natürliche Wälder“](Changelogs/V0.5.X.txt) | 48 abgeschlossene Unterversionen und 175 erledigte Aufgaben. [Umbenennung in Humanoids](Namenswechsel.md), eigenständiger Launcher, [Humanoids Administration](Verwaltung.md) im Design Mondlicht, Grafik und Klang. Die Reihe endet mit [0.5.48 und dem ebenen Flachland von Generator 4](Neues-0.5.48.md). |
| [0.4.X „Eine neue Welt für Browser, Windows und Linux“](Changelogs/V0.4.X.txt) | 44 abgeschlossene Unterversionen, 179 erledigte Aufgaben und 3 bestandene Abnahmen. Mit [0.4.44](https://github.com/R4mboX/Humanoids/releases/tag/v0.4.44) startete Lichttal auf dem Rust-Server mit drei Godot-Clients. |
| [0.3.X](Changelogs/V0.3.X.txt) | 29 abgeschlossene Unterversionen mit 118 erledigten Aufgaben. Letzte Spielversion dieser Reihe ist 0.3.29. |
| [0.2.X „Direction“](Changelogs/V0.2.X.txt) | 51 abgeschlossene und 4 verworfene Unterversionen. Die letzte Spielversion dieser Reihe ist 0.2.55. |
| [0.1.X „Boot“](Changelogs/V0.1.X.txt) | Erste spielbare Version mit Aufgaben und Abnahmen. |

Die Archive enthalten auch Zwischenstände. Den aktuellen Funktionsumfang beschreibt die [Spielanleitung](Spielanleitung.md).

## Erster Holzertrag im Webclient ab 0.5.7

Die Webversion bereitet beim Beitritt alle Katalogbilder und Audiostreams vor. Im verdeckten Hand-Viewport zeichnet sie Hand, Werkzeuge, Gegenstände am Boden und Inventarsymbole vor der Spielfreigabe. Die bestehenden vorab geladenen Modelle, Texturen und Shader bleiben gemeinsam nutzbar. Drei Durchläufe mit der Godot-Spielszene unter Linux verwendeten jeweils dieselben 27 Bilder und 21 Audiostreams. Nach dem Verlassen blieben jedes Mal vier Knoten im Szenenbaum.

Für den Vergleich auf der Wiese am Flussbogen lief Chromium bei 960 × 540 mit WebGL 2 und SwiftShader. Eine lokale Messszene spielte die bestätigten Änderungen durch Fällen, ersten Schnitt, Holz am Boden und Aufnahme zweimal am gleichen Ort ein. Die vier Werte je Durchlauf sind die jeweils längsten Bildintervalle in ms über mindestens drei Bilder bis zum Ende der Geländearbeit. Die Ladezeit reicht vom Szenenaufbau bis zur fertigen Wiese, einschließlich der hier nacheinander ausgeführten Vorbereitung. Im Spiel kann diese mit dem Verbindungsaufbau überlappen. Speicher ist der Höchstwert des Browser-Rendererprozesses.

| Stand und Profil | Erste Aktion je Phase (ms) | Wiederholung (ms) | Laden | Speicher |
| --- | --- | --- | --- | --- |
| 0.5.6 Standard | 440 / 441 / 521 / 443 | 434 / 408 / 394 / 418 | 13,09 s | 416,6 MiB |
| 0.5.7 Standard | 511 / 458 / 452 / 408 | 417 / 420 / 461 / 459 | 14,67 s | 414,9 MiB |
| 0.5.6 Sparsam | 132 / 152 / 190 / 103 | 106 / 91 / 111 / 116 | 4,37 s | 414,6 MiB |
| 0.5.7 Sparsam | 201 / 124 / 207 / 104 | 105 / 111 / 97 / 108 | 5,10 s | 408,6 MiB |

Beim ersten Schnitt sank die summierte Zeit für den Geländeaufbau in Standard von 99,3 auf 1,9 ms, in Sparsam von 86,8 auf 0,6 ms. Beim Fällen werden nur von der geänderten Krone beschattete Abschnitte neu aufgebaut. Das Anlegen der ersten Holzanzeige kostete in Standard 0,3 statt 3,4 ms und in Sparsam 0,2 statt 2,7 ms. Für die Verarbeitung der ersten Aufnahme mit Klang, Inventarbild und Hand lagen die Werte bei 1,2 statt 2,2 bzw. 1,6 statt 1,9 ms. Die längsten Bildintervalle schwanken unter Softwaregrafik weiterhin erheblich. Die Messung erfasst weder die akustische Ausgabe noch Netzlaufzeit, Fallzeit oder die serverseitigen 350 ms nach dem Auftreffen.

## Blockbilder

`world/block_model.gd` erzeugt eine einzelne belegte Zelle über denselben Geometrieaufbau wie das Gelände. Die Hand und die halb so großen abgelegten Blöcke verwenden diese Modelle. Der Bodenshader bindet die Textur an lokale Koordinaten, damit die Grasnarbe beim Fallen am Block bleibt. Die Position eines ruhenden Gegenstands liegt bereits serverseitig eine Viertelblockhöhe über dem Boden.

Nach Änderungen an Materialien, Geometrie oder Blockdefinitionen die Bilder mit Godot 4.8 und einer grafischen Sitzung aus dem Projektstamm neu rendern. Die PNG-Namen kommen aus `contracts/catalog.json`. Nur Luft hat eine eigene SVG-Umrisszeichnung.

```bash
godot --headless --path Source/godot --import
godot --path Source/godot --audio-driver Dummy --script "$PWD/Source/next/block_icons.gd"
godot --headless --path Source/godot --import
```

Die freigestellten Bilder und Importdateien in `Source/godot/ui/items/` mit einchecken. Der Spieleexport packt die importierten Texturen ein. `release.py` kopiert dieselben Bilddateien in die Humanoids Administration.

Für jeden neuen Block die sechs Flächen und die Transparenz im Gelände, in der Hand und am Boden vergleichen. Im Inventar, in der Schnellleiste und im Katalog muss dieselbe Grafik erscheinen. Die feste orthografische Kamera zeigt die Oberseite und zwei Seitenflächen in einheitlichem Licht. Die halbe Kantenlänge gilt beim Ablegen auf allen drei Achsen. Eine optionale Drehung entfällt bei reduzierter Bewegung.

## Vorbereitung beim Weltbeitritt ab 0.5.20

Vor der Spielfreigabe werden auf allen drei Plattformen die 26 Handmodelle in der eigenen Hand und in der Inventarvorschau aufgebaut. Beim Wechsel bleiben sie erhalten. Andere Figuren behalten ihren begrenzten Vorrat. Die Vorschau verwendet nach der Vorbereitung wieder die echten Inventardaten. Die verdeckten Testzeichnungen laufen während des Verbindungsaufbaus und senden keine Spielaktionen. Die Welt lädt weiterhin nur die benötigten Chunks.

Lokale Vergleichsszene bei 960 × 540 mit Softwaregrafik. Jeweils vor und nach der Änderung, Zeit bis zum Zeichenende in Millisekunden. „Vorbereitung“ misst vom Aufbau der beiden Ansichten bis zum ersten gezeichneten Bild, ohne Programmstart, Anmeldung und Landschaft. RSS ist der höchste im Abstand von 150 ms beobachtete Wert des Spielprozesses bzw. des größten Chromium-Prozesses. Einzelmessungen auf diesem Host sind keine Zielwerte für Hardwaregrafik.

| Plattform | Erstes Holz | Erstes E mit Holz | Wiederholung Holz / E danach | Vorbereitung | RSS in MiB |
| --- | ---: | ---: | ---: | ---: | ---: |
| Linux | 47 → 7 | 86 → 19 | 15 / 19 | 53 → 501 | 351 → 443 |
| Windows über Wine | 60 → 27 | 159 → 38 | 22 / 39 | 84 → 1815 | 470 → 566 |
| Chromium | 24 → 15 | 304 → 28 | 21 / 19 | 1445 → 3368 | 392 → 420 |

Im zweiten Durchgang mit neu aufgebauten Ansichten kam zuerst E mit leerer Hand, danach Holz und erneut E. Die erste Öffnung dauerte nach der Änderung 22, 77 und 22 ms in derselben Plattformreihenfolge. Nach beiden Durchgängen blieben jeweils gleich viele Knoten im Szenenbaum. In einer getrennten Linux-Probe mit lokalem Spielserver waren zweimal 26 Handmodelle, 27 Symbole und 21 Audiostreams bereit. Nach Rückkehr zum Titel waren es beide Male 53 Knoten.

## Landschaft und Einstieg ab 0.5.48

`preview 1 28 13 -42` liefert Startvorschläge für zwei Seeds bei Maßstab 1 und Meeresspiegel 28. `world-new` ohne Koordinaten wählt denselben ersten Vorschlag wie **Flachland** in der [Humanoids Administration](Verwaltung.md#welten-und-wetter). Bei Seed 13 liegt er mit Generator 4 bei X/Y/Z 560,5 / 31 / 552,5. Beim Verschieben der Vorschau verwendet der Steuerdienst die zuletzt berechneten Vorschläge mit identischen Generatorparametern erneut. Auswahl und Erstellung prüfen die tatsächliche Geländespalte.

Die gespeicherte Generatorversion bestimmt Chunks, Karte, Strömung und Klima. Generator 3 erweitert das Geländemodell von Generator 2. Die großen Relief- und Klimazonen, Abstände der Abflussmesspunkte und Radien der Seen wachsen pro Achse um den Faktor √2. Uferdetails, lokale Höhenunterschiede, Höhlen und die Breiten der Flüsse bleiben im bisherigen Maßstab. Der Abfluss folgt dem Gefälle. Die Generatorversion gehört zum Schlüssel für zwischengespeicherte Flussläufe, damit alte und neue Welten mit demselben Seed voneinander unabhängig bleiben.

Für 96 Seeds wurden mit beiden Generatoren je 3.072 × 3.072 Blöcke um den Ursprung mit sechs Blöcken Abstand abgetastet. Im Raster wurden seitlich angrenzende Felder desselben Bioms zusammengefasst. Über Flachland, Laubwald, Hügelland, Gebirge und Schneefeld stieg der flächengewichtete Median von rund 97.000 auf 212.000 Quadratblöcke (Faktor 2,19). Die Werte sind Näherungen. Gebiete am Kartenrand sind angeschnitten, schmale Gewässer können zwischen zwei Messpunkten liegen.

Generator 4 bestimmt das Gefälle und die Vegetationszonen vor dem Abflachen. Das Flachland liegt durchgehend zwei Blöcke über dem eingestellten Meeresspiegel. Der Übergang beginnt im angrenzenden Wald oder Hügelland. Am Ufer bleibt eine niedrigere Stufe erhalten. Die Startplatzsuche nutzt die vollen 24 Schritte bis zum Wasser und erweitert bei Maßstäben über 1 ihren Suchradius. Nur ein durchgehend ebener Platz mit 25 × 25 trockenen Blöcken im Flachland erhält die Kennzeichnung `plain`. Eine manuell ausgewählte sichere Lichtung darf weiterhin kleiner sein.

Bei 32 Seeds und fünf Kombinationen aus Maßstab und Meeresspiegel (1/28 sowie 0,7 und 2 mit je 21 und 36) lagen alle 1.400.606 abgetasteten Flachlandspalten auf der Sollhöhe. Alle 160 Durchläufe lieferten vier Vorschläge und jeweils mindestens zwei Flachlandplätze ohne Höhenunterschied. Bei Generator 1, 2 und 3 blieben jeweils 756 Vergleichschunks einschließlich Objekten und Strömung gegenüber 0.5.47 unverändert.

### Lokale Kosten der Erzeugung

Rust im Release-Profil, elf Seeds bei 1/28, je ein separater Prozess pro Generator. Zeiten sind Mediane der reinen Berechnung ohne Übertragung und Zeichnen. Pro Seed zuerst die Suche, dann 100 Chunks um den Einstieg und anschließend zwei Vorschauen mit je 129 × 129 Pixeln. Der Speicherwert ist der höchste gemessene Prozesswert über den gesamten Durchlauf.

| Messung | Generator 1 | Generator 2 | Generator 3 | Generator 4 |
| --- | ---: | ---: | ---: | ---: |
| Suche nach vier Einstiegen | 1,85 ms | 55,19 ms | 53,27 ms | 49,87 ms |
| Ein Chunk, Mittel je Seed | 0,59 ms | 0,96 ms | 0,92 ms | 0,91 ms |
| Vorschau über 1.032 Blöcke | 36,67 ms | 80,52 ms | 88,45 ms | 79,07 ms |
| Vorschau über 4.128 Blöcke | 38,59 ms | 179,86 ms | 162,98 ms | 156,71 ms |
| Spitzenwert des residenten Speichers | 3.148 KiB | 4.576 KiB | 4.368 KiB | 4.452 KiB |

## Grafik und Wind ab 0.5.35

Die Werkzeuge in `Source/next/` verwenden die Vorlagen des früheren Clients aus `Source/client/`. Sie laufen nur beim Erneuern der Ressourcen. Der Godot-Export lädt die eingecheckten Modelle, Texturen und Importdateien unabhängig vom früheren Renderer. Die Gegenstände und die Kleidung in der Inventaransicht nutzen dieselben Ressourcen wie in der Welt.

| Vorlage oder Änderung | Erzeugung aus dem Projektstamm | Verwendung |
| --- | --- | --- |
| Bäume, Beeren, Totholz, entfernte Werkbank | `node Source/next/botany.mjs` | `world/woods/grove.glb` und Pflanzentexturen |
| Fichten | `node Source/next/spruce.mjs` | `world/woods/spruce.glb`, `spruce.png` und `needles.png` |
| Lagerfeuer | `node Source/next/firewood.mjs` | `world/models/99.glb` |
| Fackel | `node Source/next/torch.mjs` | `world/models/101.glb` |
| Hände, Gegenstände, Griffe, Ausrüstung | `node Source/next/models.mjs` | `world/models/` und `contracts/grips.json` |
| Wolken | `node Source/next/clouds.mjs` | `world/clouds.png` mit Dichte, Grobstruktur und zwei Gradienten |
| Entladungen | `node Source/next/lightning.mjs` | `world/lightning.png` mit Kern, Leuchten und Streulicht |

Flachs (`world/woods/flax.glb`), Astangel, Lachs und Forelle (`world/models/105.glb` bis `107.glb`) liegen als eigene Modelle im Godot-Projekt. `models.mjs` schreibt die gesamte Datei `contracts/grips.json` aus den älteren Werkzeugdaten neu. Bei einem erneuten Export die aktuellen Griffdaten einschließlich der Astangel (105) beibehalten.

Für die Erzeugung wurden Node 24, die Projektabhängigkeiten und für die Canvas-Vorlagen Chromium über Playwright verwendet. Die beiden Wettertexturen sind Datenfelder. Beim Import Mipmaps erzeugen, die Alpharänder unverändert lassen und verlustfrei speichern. Bei Änderungen der Werkbank beide Modellwerkzeuge ausführen. Für Blockmaterialien anschließend wie unter [Blockbilder](#blockbilder) beschrieben die gemeinsamen Icons erneuern.

Die Windquelle sitzt drei Blöcke von der Kamera entfernt. Die Position folgt der Kamera unmittelbar, nur die Richtung wird geglättet. Bei einem lokalen Vergleich mit konstantem Wind wurden Stehen, Gehen und Rennen in beide Richtungen mit Gegen-, Rücken- und Querwind gemessen. Die Abweichung vom jeweiligen Ruhepegel des Testsignals lag gerundet bei 0,00 dB. Das Spielgeräusch wurde außerdem mit den Clients für Linux und Web abgespielt.

### Vergleich am Flussbogen

Beide Stände verwenden dieselbe lokale Bildstrecke mit Wiese, Fenster, Ufer, Wald und Höhle. Chromium lief mit WebGL 2 und SwiftShader bei 960 × 540. Die Desktop-Exporte verwendeten Mesa llvmpipe bei 1280 × 720, unter Windows über Wine. Die Zeiten zeigen das Verhalten dieser Software-Renderer. Für Aussagen zu Grafikkarten braucht es Messungen auf den jeweiligen Geräten.

Die Bildzeit ist der Median der fünf Szenenmediane. P95 bezeichnet den höchsten szenenweisen Wert, Ladespitze den längsten Bildabstand beim Aufbau der Landschaft. Der Speicherwert ist der höchste gemessene Prozessspeicher des Renderers beziehungsweise des Spiels. Die letzte Spalte reicht vom Start der Messszene bis zur ersten bereitstehenden Umgebung. Standard misst 20 Bilder je Szene, Sparsam acht.

| Client | Profil | Version | Bildzeit (ms) | P95 (ms) | Ladespitze (ms) | Speicher (MiB) | Bereit (ms) |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: |
| Web | Standard | 0.5.25 | 633,8 | 1795,7 | 1903,6 | 381,5 | 5103 |
| Web | Standard | 0.5.35 | 625,5 | 1149,7 | 1685,8 | 390,1 | 5700 |
| Web | Sparsam | 0.5.25 | 145,9 | 228,8 | 2428,6 | 380,4 | 4754 |
| Web | Sparsam | 0.5.35 | 130,5 | 286,3 | 1881,2 | 388,8 | 3976 |
| Linux | Standard | 0.5.25 | 102,9 | 156,7 | 234,4 | 489,4 | 781 |
| Linux | Standard | 0.5.35 | 93,0 | 159,7 | 321,9 | 590,5 | 1138 |
| Linux | Sparsam | 0.5.25 | 42,6 | 108,7 | 348,0 | 469,7 | 784 |
| Linux | Sparsam | 0.5.35 | 31,7 | 82,1 | 1283,1 | 509,2 | 2632 |
| Windows | Standard | 0.5.25 | 109,2 | 178,4 | 307,6 | 622,5 | 1129 |
| Windows | Standard | 0.5.35 | 117,7 | 209,2 | 371,3 | 714,9 | 1800 |
| Windows | Sparsam | 0.5.25 | 83,2 | 164,9 | 693,9 | 556,4 | 1889 |
| Windows | Sparsam | 0.5.35 | 57,3 | 134,7 | 851,2 | 580,8 | 1720 |

Die Web-Messszene übertrug 15,93 statt 14,28 MB. Der Median im Wald sank im Standardprofil von 1.331 auf 1.097 ms. Am Ufer stieg er von 559 auf 575 ms. In Wine benötigte das Standardprofil mehr Speicher und zeigte längere Bildzeiten. Beim Start protokollierte Wine in beiden Versionen einen Fehler zu `CreateDispatcherQueueController`. Die Messstrecke lief jeweils bis zum Ende.

Beim zweiten Durchlauf unter Linux sank die Ladespitze von 0.5.35 in Sparsam von 1.283 auf 208 ms. Die Umgebung war nach 673 ms bereit, in 0.5.25 nach 715 ms. Die Bildzeiten lagen bei 38,4 und 38,1 ms. Im Standardprofil lagen die Bildzeiten beim zweiten Durchlauf bei 111,5 und 113,6 ms. Der zusätzliche Speicherbedarf blieb dort auch im zweiten Lauf sichtbar.

## Ressourcen und Klang ab 0.5.46

- Beim Export der Rotbuchen erzeugt `tree(..., true)` den stehenden Stamm mit gemeinsamen Querschnitten. Das getrennte Modell liefert weiterhin Stumpf, Stammstück und Krone für die Fallanimation. Nach Änderungen an der Rinde `node Source/next/botany.mjs` ausführen.
- `world/moon.png` ist die Farbtextur für Himmel und Wasser. Der Ausschnitt in `world/sky_color.gdshaderinc` berücksichtigt den Rand der Aufnahme. Die Szene am Flussbogen mit `--set=title` in 1920 × 1080 rendern. Das erzeugte `night.webp` unter `Source/godot/ui/art/` wird auch beim Bau des Launchers eingebettet.
- Der Titelspieler im Autoload `Sound` verwendet `audio/alien_cave.ogg`. Die Verstärkung um 6,02 dB gilt zentral für den Musikbus. Die vier Einzelaufnahmen `audio/kernholz1.wav` bis `kernholz4.wav` gehören zum Vorladen der Effekte und werden beim Kontakt der Axt ausgelöst.
- Regen und Blätterrauschen folgen der Kamera in zwei und vier Blöcken Höhe. Nur der Bach behält eine geglättete Position in der Welt. Um die Dämpfung durch Bewegung zu messen, denselben konstanten Ton pro Quelle im Stand und beim Laufen vergleichen. Die natürlichen Aufnahmen selbst schwanken im Pegel.

## Vegetation und Erz ab 0.6

Generator 5 verwendet in `Source/rust/src/generator/mod.rs` die Biomreihenfolge aus dem Katalog. `BEECH_PERCENT` bezeichnet den Anteil erhaltener Rotbuchen nach den bisherigen Standort- und Abstandsregeln. Im Flachland gelten 25 %, sonst 100 %. Der zusätzliche Wurf verwendet Feld 42. Ausgeschiedene Standorte bleiben frei. Pflanzungen und die Generatoren 1 bis 4 bleiben unverändert.

Vergleich von Generator 4 und 5 auf einem Zweiergitter von −1024 bis unter 1024 in X und Z mit Maßstab 1 und Meeresspiegel 28. Bei den Seeds 13, 1458836482 und 4215 fielen auf 776.173 geprüfte Flachlandpositionen zuvor 4.703 und danach 1.137 Bäume. Das entspricht 60,6 und 14,6 Bäumen je 10.000 Positionen. Alle übrigen Biome behielten ihre Standorte.

Generator 6 halbiert nach der Artenwahl ausschließlich natürliche Brombeeren mit Feld 43. Auf dem Vierergitter derselben Flächen und Seeds blieben 802 von 1.614 Sträuchern und alle 2.017 Walderdbeeren an ihren Standorten.

### Fichten ab Generator 7

Auf Gras mit höchstens einer Stufe Höhenunterschied klassifiziert der Generator geeignete Gebirgshänge ab sieben Blöcken über dem Meer als Bergwiesen und höheres Hügelland ab sechs Blöcken als Hochland. Die bestehenden Abstands- und Dichtefilter wählen die Baumstandorte. Auf diesen Plätzen ersetzt eine Fichte gelegentlich die Rotbuche. Der Laubwald ist immer ausgeschlossen. Bis acht Geländeeinheiten vom Rand eines Flusslaufs hat die Wiesenfichte Vorrang (5 %). Sonst gelten in Bergwiesen 8 % Bergfichte, im Hügelland 6 % Waldfichte und im Hochland 7 % Wiesenfichte. Außerhalb dieser Bereiche entstehen keine natürlichen Fichten.

Die Modelle und Texturen erzeugt `node Source/next/spruce.mjs` aus den drei Formen in `spruce.js`. Die Objektart Baum bleibt 0. Das gespeicherte Feld `state.spruce` kennzeichnet Fichten und `state.form` speichert Wiesen-, Wald- oder Bergfichte (0 bis 2). Fehlendes `spruce` bedeutet Rotbuche.

### Kohle ab Generator 8

[Die Erzverteilung](../Source/rust/src/generator/ore.rs) prüft in jedem Würfel mit zehn Blöcken Kantenlänge mit 42 % Wahrscheinlichkeit einen Startpunkt. Nur Fels kommt infrage. Eine Ader umfasst drei bis acht über gemeinsame Flächen verbundene Blöcke. Benachbarte Chunks berechnen dieselbe Ader und übernehmen jeweils ihren eigenen Teil.

### Bestehende Welten ab 0.7.34

Die frühere Gegenstands-ID 96 bleibt reserviert. Beim Lesen von Spielständen ersetzt der Server sie vor der Katalogprüfung durch Fels (ID 1). Das gilt für alle gespeicherten Stapel und die Zutaten in laufenden Aufträgen. Mengen, Herkunft und Zeiten bleiben erhalten. Der nächste reguläre Schreibvorgang speichert die neuen IDs. Die sechs Werkbankrezepte für Steinwerkzeuge, Brennofen und Steinmetztisch verwenden die in der [Spielanleitung](Spielanleitung.md) angegebenen Mengen Fels.

Die frühere Objektart 6 entfällt unabhängig von der Generatorversion. Die bisherigen Standorte bleiben bei der Verteilung von Bäumen, Totholz, Sträuchern und Flachs frei. Der Server überspringt gespeicherte Objekte dieser Art beim Laden der Weltabschnitte. Sie hinterlassen keine Gegenstände. Block 6 bleibt Kies.

### Höhlen ab Generator 13

[Die Höhlengenerierung](../Source/rust/src/generator/caves.rs) berechnet die Lage der Gänge und Seitenarme pro Weltspalte. An Kreuzungen weiten sich die Gänge zu Kammern. Unter flachem Boden und Wasser bleiben mindestens vier Deckschichten erhalten. Eine obere Galerie kann seitlich in steile Felswände münden. Vorkommen wachsen erst nach dem Aushöhlen und prüfen auch außerhalb des Chunks dieselbe Felsverteilung. Die ursprüngliche Spaltenberechnung bleibt für Generator 1 bis 12 erhalten.

### Flachs ab Generator 9

[Der Generator](../Source/rust/src/generator/mod.rs) wählt mit Feld 58 mögliche Gruppenmittelpunkte aus (0,25 %). Ein Standort braucht freien Grasboden über dem Meer, höchstens eine Stufe Gefälle und eine Temperatur über 4 °C. Damit keine Einzelpflanzen entstehen, muss mindestens ein direkter Nachbar des Mittelpunkts ebenfalls geeignet sein und darf höchstens eine Stufe höher oder tiefer liegen. Jede Pflanze hat eine eigene Objektkennung. Seit 0.6.32 speichert der Server bei der [Ernte](Protokoll.md#ernte-und-essen) die Entfernung der einzelnen Pflanze.

## Klang ab 0.6

Beim Fällen von Rotbuchen und Fichten erklingt „Schwerer Stamm“. Die [Quellen des Baumfallgeräuschs](Baumfall.md) sind separat aufgeführt.

### Schwung und Kontakt

Werkzeuge bleiben beim Schwingen stumm. Nur Waffen mit eigenem Schwungklang erhalten im Katalog `swing_sound: true`. Ihr Grundpegel beträgt lokal 0,06 und für Mitspieler 0,075. Materialtreffer erklingen am Kontaktpunkt. Die Spitzhacke wechselt auf Fels zwischen vier Granitklängen (Pegel 0,39).

Der Effekt „Riss“ für bestätigten Fallschaden in `Source/godot/audio/riss.wav` verwendet bearbeitete Ausschnitte von Zane Little Music unter CC0 aus [Deep Bone Crack/Break SFX](https://opengameart.org/content/deep-bone-crackbreak-sfx) und [Fleshy Bone Break/Snap SFX](https://opengameart.org/content/fleshy-bone-breaksnap-sfx). Der Schnitt enthält keinen zusätzlichen Aufprall.

### Erzgruppen ab Generator 11

Das 10er-Raster der Kohle bestimmt auch die Startpunkte der Metallerze. Freie Rasterzellen können je nach Höhe Kupfer- oder Eisenerz enthalten. Außerhalb der Reichweite der bisherigen Kohlevorkommen wachsen Gruppen von 3 bis 8 Blöcken über gemeinsame Flächen. Beide Seiten der Chunkgrenze berechnen die Gruppe vor dem Zuschneiden.

## Zielauflösung ab 0.7.47

Für Browser, Windows und Linux Vorschauen und Bildvergleiche bei 1920 × 1080 mit 100 % 3D-Auflösung und normaler Menügröße aufnehmen. Die Referenzfläche in Godot beträgt 1920 × 1080. Bei Standardgröße entsprechen 1,5 Bildpunkte einer logischen UI-Einheit. Dadurch behalten HUD, Menüs und Zeiger ihre Proportionen. Die 3D-Auflösung wird davon unabhängig auf die tatsächliche Ausgabefläche angewendet, auch für den Küstenhintergrund. Zusätzlich kleinere Fenster und abweichende Seitenverhältnisse prüfen.
