# R4Craft entwickeln

Für das Spiel ab 0.4 gehören das Godot-Projekt, der Rust-Server und die lokale Python-Verwaltung zusammen. Drei Exporte teilen sich Szenen, Daten und Grafik. Das Spiel läuft mit dem Compatibility-Renderer. Der reguläre Browserexport nutzt WebGL 2 und einen einzelnen Thread. Auf dem PC übernimmt ein Worker-Pool den Geländeaufbau. Alle Clients sprechen dasselbe [WebSocket-Protokoll](Protokoll.md). Der Server entscheidet über Bewegung, Sichtbereich, Aktionen und Speichern.

| Ort | Inhalt |
| --- | --- |
| `Source/godot/` | Spiel, Anmeldung, Oberfläche, Ton und Weltanzeige |
| `Source/contracts/` | Gemeinsame Definitionen für Katalog, Protokoll, Griffpunkte und Einstellungen |
| `Source/rust/` | Unabhängiger Linux-Server, Simulation, SQLite, Konten und Steuerung |
| `Source/panel/` | Python 3.13, FastAPI, Jinja und HTTPX für die private [Verwaltung](Verwaltung.md) |
| `Source/launcher/` | Rust-Programm mit eigener Versionsnummer für Windows und Linux |
| `Source/next/` | Exporte, Messwege, Startseite und Paketwerkzeuge |
| `Source/deploy/` | Systemd, Polkit und Caddy für den [Betrieb](Betrieb.md) |

Die älteren TypeScript-Quellen dienen als Vergleich und liefern weiterhin Ressourcen. Für eine Rückkehr zu 0.3.29 den [damaligen Gesamtstand](Entwicklung-0.3.md) verwenden. Der ausführliche [Entwicklungsbericht](Neubau.md) enthält Messwerte und die Schritte des Umbaus.

## Lokale Arbeitsumgebung

Alle Beispiele beginnen im Projektstamm. Der Buildhost braucht Python 3.13, Git, Rust 1.100 mit Cargo, eine C-Werkzeugkette und MinGW-w64 für den Windows-Helfer. Der festgelegte Linux-Editor von Godot 4.8 und die zugehörigen Exportvorlagen lassen sich ohne Desktop installieren. Lokale Daten, Zugangspasswort, Zertifikate, Wine-Profil und Spieltests bleiben unter `Temp/`. Das produktive Datenverzeichnis bleibt unberührt.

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

### Eigene Daten und eigener Zugang

Für die erste lokale Welt eine neue Ablage erzeugen. Den Pfad für spätere Starts aufbewahren. Den zusätzlichen Zugriffsschutz über die Standardeingabe setzen und ein eigenes Testkonto im Spiel registrieren.

~~~bash
umask 077
export R4_DATA="$(mktemp -d "$PWD/Temp/v04/lokal-XXXXXXXX")"
server="$CARGO_TARGET_DIR/release/r4craft-server"
read -rs -p "Lokales Zugangspasswort mit mindestens acht Zeichen " passwort
printf '\n'
printf '%s\n' "$passwort" | "$server" access
unset passwort
"$server" world-new Testtal 13 1 28
printf '%s\n' "$R4_DATA"
~~~

Der Befehl für die Welt erwartet Name, Seed, Maßstab und Meeresspiegel. Optional folgen die ganzzahligen X- und Z-Koordinaten einer geprüften Startfläche. `world-info` zeigt die gewählte Welt. Für folgende Starts dieselbe Ablage und dieselbe Binärdatei verwenden. Das Spiel allein starten und zum Beenden Strg+C drücken.

~~~bash
export R4_BIND=127.0.0.1:18471 GAME_ORIGIN=https://127.0.0.1:18444 TRUST_LOCAL_PROXY=1
"$server"
~~~

In einem zweiten Terminal Caddy im Projektstamm starten. Den regulären Export ohne den privaten Veröffentlichungsordner als Dokumentenstamm verwenden.

~~~bash
export XDG_DATA_HOME="$PWD/Temp/v04/caddy/data" XDG_CONFIG_HOME="$PWD/Temp/v04/caddy/config"
export R4_WEB="$PWD/Temp/v04/build/web"
/opt/r4craft/caddy run --config Source/next/Caddyfile --adapter caddyfile
~~~

Die lokale Seite liegt unter [https://127.0.0.1:18444](https://127.0.0.1:18444). Der Browser braucht ein eigenes Testprofil mit Vertrauen in die lokale Caddy-CA. Das Zertifikat befindet sich unter `Temp/v04/caddy/data/caddy/pki/authorities/local/root.crt`. Der Desktop-Parameter `--local-ca` legt zugleich die Zieladresse auf diesen lokalen HTTPS-Dienst fest. Damit funktionieren auch WSS und ein lokaler Test des Anmeldefensters.

~~~bash
ca="$PWD/Temp/v04/caddy/data/caddy/pki/authorities/local/root.crt"
export HOME="$PWD/Temp/v04/home" WINEPREFIX="$PWD/Temp/v04/wine"
Temp/v04/build/linux/R4Craft.x86_64 -- --local-ca="$ca"
wine Temp/v04/build/windows/R4Craft.exe -- --local-ca="$(winepath -w "$ca")"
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
| [0.4.X „Eine neue Welt für Browser, Windows und Linux“](Changelogs/V0.4.X.txt) | 44 abgeschlossene Unterversionen, 179 erledigte Aufgaben und 3 bestandene Abnahmen. Mit [0.4.44](https://github.com/R4mboX/r4craft-web/releases/tag/v0.4.44) startete Lichttal auf dem Rust-Server mit drei Godot-Clients. |
| [0.3.X](Changelogs/V0.3.X.txt) | 29 abgeschlossene Unterversionen mit 118 erledigten Aufgaben. Letzte Spielversion dieser Reihe ist 0.3.29. |
| [0.2.X „Direction“](Changelogs/V0.2.X.txt) | 51 abgeschlossene und 4 verworfene Unterversionen. Die letzte Spielversion dieser Reihe ist 0.2.55. |
| [0.1.X „Boot“](Changelogs/V0.1.X.txt) | Erste spielbare Version mit Aufgaben und Abnahmen. |

Die Archive enthalten auch Zwischenstände. Den aktuellen Funktionsumfang beschreibt die [Spielanleitung](Spielanleitung.md).
