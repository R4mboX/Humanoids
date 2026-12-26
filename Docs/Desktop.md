# Humanoids für Windows und Linux

Für bestehende Installationen gilt die [Anleitung zum Namenswechsel](Namenswechsel.md).

## Spielarchive ab 0.4.37

Beide x86_64-Pakete enthalten die reguläre Godot-Ausgabe, `Humanoids.pck`, die Versionsangaben in `build.json`, eine kurze Startanleitung und `Lizenzen.txt`. Die PCK-Datei ist identisch mit der des dazugehörigen Webexports. Die [Hinweise von Godot](https://docs.godotengine.org/en/stable/about/complying_with_licenses.html) sind berücksichtigt. Der verwendete Editor liefert den Lizenztext der Engine und die Angaben zu eingebundenen Komponenten. Dazu kommen die MIT-Lizenz von Humanoids und die beiden Schriftlizenzen.

| Ziel | System und Grafik | Start |
| --- | --- | --- |
| Windows x86_64 | Windows 10 oder neuer, OpenGL 3.3, aktueller Grafiktreiber | ZIP entpacken und `Humanoids.exe` öffnen |
| Linux x86_64 | glibc ab 2.34, X11 oder Wayland, OpenGL 3.3 | Mit `tar -xzf` entpacken und `./Humanoids.x86_64` ausführen |

Die Systemangaben sind die unterstützte Zielumgebung. Die [Systemanforderungen der Engine](https://docs.godotengine.org/en/stable/about/system_requirements.html) und die tatsächlich benötigten Bibliotheken der Exporte bilden die Grundlage. Der Linux-Export ist gegen libc und libm gelinkt und lädt Grafik-, Fenster- und Audiotreiber zur Laufzeit. Getestet wird auf Debian mit X11 und unter Wine 10. Das Windows-Paket bleibt eine native EXE. Eine Prüfung auf einem echten Windows-Desktop ist nicht erfolgt. Auf beiden Systemen braucht das Spiel eine Internetverbindung zum Server.

### Ordner neben dem Launcher ab 1.2.0

| Zweck | Pfad relativ zur Launcher-Datei |
| --- | --- |
| Geprüfte Spielarchive und neue Startpakete | `Releases/` |
| Spiel, je Version | `Game/versions/<Version>/` |
| Auswahl, Startbestätigung und Sperre | `Game/state/` |
| Protokoll des Spielstarts | `Game/diagnose/spiel.log` |

Die Verzeichnisse gehören der spielenden Person. Groß- und Kleinschreibung und die Anordnung der Dateien innerhalb des Spielarchivs beibehalten. Pfade mit Leerzeichen funktionieren. Godot legt Fensterkonfiguration und Diagnosen im eigenen Benutzerverzeichnis für Humanoids ab. Die persönlichen Spieloptionen bleiben mit dem Konto auf dem Server verbunden. Unter Windows ruft das Spiel die mitgelieferte `HumanoidsVault.exe` für die Anmeldeinformationsverwaltung auf. Unter Linux kann das optionale `/usr/bin/secret-tool` mit einem Secret Service die Sitzung merken. Ohne diese Funktion gilt die Anmeldung nur bis zum Beenden des Programms.

## Bau und Veröffentlichung

Benötigt werden Python 3.13, Git, der [festgelegte Godot-Editor mit Exportvorlagen](Neubau.md) und MinGW-w64 GCC 14-posix. Die Vorlage jedes nativen Clients wird am SHA-256-Wert geprüft. Den Schalter `--trial` nur für lokale Proben benutzen. So markierte Pakete sind von der Veröffentlichung ausgeschlossen.

~~~bash
export MINGW_CC=x86_64-w64-mingw32-gcc-posix
python3 Source/next/desktop.py --tag "v$(cat Source/VERSION)" --output Temp/pakete
~~~

Der Paketbau prüft Spielversion, Protokoll und Katalog sowie den Commit und einen eventuell schon vorhandenen Tag vor und nach den Exporten. Bei einem regulären Bau muss der Arbeitsbaum sauber sein. Der Ausgabeordner muss neu sein. Die Skripte kopieren nur die vorgesehenen Dateien und setzen feste Archivzeiten und Ausführungsrechte. `release.json` dient der lokalen Zuordnung der Pakete zum Git-Stand.

Das Ziel ist [R4mboX/Humanoids auf GitHub Releases](https://github.com/R4mboX/Humanoids/releases). Die [Release-API](https://docs.github.com/en/rest/releases/releases) und die [Datei-API](https://docs.github.com/en/rest/releases/assets) sind vom Paketbau getrennt. Das Uploadwerkzeug gleicht den Hauptzweig ab und lädt ausschließlich die ausgewählten Dateien in einen Entwurf. Nach einem Verbindungsfehler können identische Dateien im selben Entwurf weiterverwendet werden. Vor Veröffentlichung müssen Namen, Größe und Prüfsumme jeder hochgeladenen Datei stimmen. Ein normaler Entwicklungspush erzeugt weder einen Tag noch einen stabilen Release.

## Signierte Versionsdaten ab 0.4.38

Die [festen Links auf die jüngste Veröffentlichung](https://docs.github.com/en/repositories/releasing-projects-on-github/linking-to-releases) lauten [humanoids-stable.json](https://github.com/R4mboX/Humanoids/releases/latest/download/humanoids-stable.json) und [humanoids-stable.sig](https://github.com/R4mboX/Humanoids/releases/latest/download/humanoids-stable.sig). Sie funktionieren ab der ersten vollständigen stabilen Veröffentlichung. Entwürfe und Vorabversionen bleiben außerhalb dieses Kanals. Für die Dateien selbst verwendet der Launcher ausschließlich die vollständige HTTPS-Adresse unter dem passenden Versionstag.

Die Signatur besteht aus 64 Byte Ed25519 über die unveränderten UTF-8-Bytes des Dokuments. Format 1 enthält Kanal, Ausgabe- und Ablaufzeit in Unix-Sekunden, Spielversion, Commit, Protokolle, Mindestversion des Launchers, Hinweise und die Pakete. Pro Betriebssystem sind die x86_64-Archive für Spiel und Erstinstallation mit exakter URL, Bytelänge und SHA-256 enthalten. Für die lokale Erstinstallation hat `humanoids-install.json` die eigene Kennung `bundle` und enthält nur die beiden Spiele. Damit ist die Erstversion unabhängig von der Verfügbarkeit von GitHub prüfbar.

Vor jeder Online-Auswahl werden die Signatur, der vollständige Dateisatz, die Plattform, der Kanal und die Aktualität geprüft. Die Online-Angaben gelten ein Jahr. Bei Ausstellung mehr als zehn Minuten in der Zukunft die Systemzeit kontrollieren. Der höchste bereits akzeptierte Online-Stand bleibt auch bei einer lokalen Rückkehr erhalten. Ein ausgetauschtes Dokument derselben Versionsnummer wird abgelehnt. Korrekturen bekommen eine höhere Version. Bei ausbleibenden Veröffentlichungen vor dem Ablauf einen neuen Stand vorbereiten. Diese Auswahl berücksichtigt die [Hinweise von The Update Framework zu veralteten Versionsdaten](https://theupdateframework.io/docs/security/).

### Schlüssel und Arbeitsablauf

Für die Signatur dient ein separates Ed25519-Schlüsselpaar. Der öffentliche Teil besteht aus 32 rohen Bytes. `HUMANOIDS_RELEASE_PUBLIC_KEY` bezeichnet auf dem Buildhost den absoluten Dateipfad. Ohne gesetzten Pfad wird `Source/launcher/update-key.pub` verwendet. Der öffentliche Schlüssel wird beim Kompilieren eingebettet. Eine nachträgliche Änderung einer Umgebungsvariable auf dem Spieler-PC hat darauf keinen Einfluss. Ein Entwicklungsbau ohne Schlüssel akzeptiert keine Updates. Unter `rehearsal` wird ausschließlich der über `HUMANOIDS_TEST_PUBLIC_KEY` angegebene getrennte Testschlüssel eingebettet.

Für den ersten Release verwahrt der Betreiber den privaten Teil lokal außerhalb des Repository-Inhalts. Die Datei ist nur für den Eigentümer lesbar. Die Erzeugung und beide Signiervorgänge laufen in einem eigenen Netzwerk-Namensraum mit gesperrten IP-Sockets. Der Host selbst bleibt online. Die Signaturen werden vor der Veröffentlichung mit dem eingebetteten öffentlichen Schlüssel geprüft. Eine getrennte, geschützte Sicherung des privaten Schlüssels aufbewahren. Bei Umzug auf ein Offlinegerät dasselbe Schlüsselpaar weiterverwenden.

#### Separates Signiergerät

Auf dem Signiergerät den öffentlichen Teil des vorhandenen Schlüssels mit OpenSSL und Python 3 exportieren. Die folgenden Befehle legen eine neue Datei an. Eine vorhandene Datei bleibt unberührt.

~~~bash
openssl pkey -in "$schluessel" -pubout -outform DER | python3 -c '
from pathlib import Path
import sys
data = sys.stdin.buffer.read()
prefix = bytes.fromhex("302a300506032b6570032100")
if len(data) != len(prefix) + 32 or not data.startswith(prefix):
    raise SystemExit("Öffentlicher Ed25519-Schlüssel erwartet")
with Path("update-key.pub").open("xb") as file:
    file.write(data[len(prefix):])
'
sha256sum update-key.pub
~~~

Nur `update-key.pub` übertragen und die Prüfsumme am Buildhost mit dem Signiergerät abgleichen. Der private Schlüssel verbleibt auf dem Signiergerät. Das Signierwerkzeug prüft vor dem Schreiben einer Signatur, ob dort der zum öffentlichen Schlüssel passende private Schlüssel gewählt wurde.

1. Spielarchive erstellen. Mit `python3 Source/next/manifest.py prepare bundle "$ordner" --notes "$hinweise"` das Installationsdokument erzeugen. Das Signiergerät braucht die Versionsdaten, die zugehörigen Prüfwerte und die vertrauenswürdig übertragenen Paketangaben. Diese vor dem Signieren mit dem geplanten Commit und den erzeugten Paketgrößen abgleichen.
2. Auf dem Signiergerät mit einer vertrauenswürdigen Kopie der Werkzeuge und dem passenden öffentlichen Schlüssel `python3 Source/next/manifest.py sign bundle "$ordner" --key "$schluessel"` ausführen. Für ein Gerät mit ausschließlich OpenSSL lautet der direkte Signierbefehl nach dem manuellen Schlüsselabgleich `openssl pkeyutl -sign -rawin -inkey "$schluessel" -in humanoids-install.json -out humanoids-install.sig`. Nur die Signatur zurückgeben. Mit `python3 Source/next/manifest.py verify bundle "$ordner"` prüfen. Die signierten Installationsdaten dienen der internen Prüfung beim Bau der Startpakete. Sie werden nicht in die Launcher-Archive kopiert.
3. Den gleichen Ablauf für `prepare stable`, `humanoids-stable.json`, `humanoids-stable.sig` und `verify stable` wiederholen. Für Launcher bis 1.0.2 erzeugt das Werkzeug zusätzlich vier gleichwertige Downloadnamen, das Dokument `r4craft-stable.json` und die Signatur `r4craft-stable.sig`. Zum Signieren mit dem Python-Werkzeug müssen die Pakete unter beiden Namen vorliegen. Bei einer manuellen Signatur auch das zweite stabile Dokument prüfen und signieren. Beide Signaturen zurückgeben. Die öffentlichen Downloads verwenden keine Repository-Anmeldung.
4. `python3 Source/next/github.py "$ordner" --notes "$hinweise"` prüft den Git-Stand, beide Signaturen, Zeitfenster und Dateizuordnungen. Nur für den expliziten Upload kommen `--installation "$paket" --draft --token-file "$zugang"` hinzu. Das Erstellen des Entwurfs allein schaltet den Kanal noch nicht um.

Bei einem geplanten Schlüsselwechsel zuerst einen mit dem bisherigen Schlüssel signierten Stand mit neuem Launcher und dem neuen eingebetteten öffentlichen Schlüssel verteilen. Den Übergangsstand samt Installationshinweisen erhalten. Ältere Launcher, die den Wechsel verpasst haben, brauchen das separat verifizierte Startpaket. Bei Verlust des bisherigen Schlüssels den neuen öffentlichen Schlüssel über einen unabhängigen vertrauenswürdigen Weg bestätigen und den Launcher neu installieren. Ein über dieselbe Downloadadresse angebotener fremder Schlüssel wird nie automatisch übernommen.

## Launcher ohne mitgeliefertes Spiel

Lade auf der [Spielseite](https://humanoids.r4server.eu) das Paket mit `Humanoids-Start` im Namen herunter. Entpacke es in einen eigenen beschreibbaren Ordner. Es enthält nur den Launcher, die Anleitung und die Lizenzhinweise. Unter Windows öffnest du `Humanoids-Launcher.exe`, unter Linux mit X11 oder XWayland `./Humanoids-Launcher`.

1. **Installieren** lädt das passende Spielarchiv herunter. Die erste Installation braucht eine Internetverbindung. Der Launcher prüft das signierte Versionsdokument, die Größe und die SHA-256-Prüfsumme des Archivs. Bereits vorhandene, passende Downloads in `Releases/` lassen sich erneut verwenden.
2. **Spielen** startet das entpackte Spiel. Launcher, `Game/` und `Releases/` bleiben zusammen. Du kannst den gesamten Ordner bei geschlossenem Spiel verschieben.
3. **Verknüpfung anlegen** erstellt eine Verknüpfung auf dem Desktop zum geöffneten Launcher. Unter Linux gilt der XDG-Desktopordner. Manche Desktopumgebungen verlangen eine Bestätigung, bevor sie die Datei ausführen. Nach einem Umzug die Verknüpfung neu anlegen.

Beim Öffnen und bei **Erneut prüfen** ruft der Launcher den öffentlichen Kompatibilitätsstatus und den stabilen GitHub-Kanal ab. Auch ohne Verbindung kannst du ein bereits installiertes kompatibles Spiel starten. Zum Beitreten brauchst du eine Verbindung zum Server. Bei einem Protokollwechsel zeigt der Launcher an, wenn ein Update erforderlich ist. Der Aufruf aus dem Spiel öffnet den benachbarten Launcher oder die [Release-Seite](https://github.com/R4mboX/Humanoids/releases/latest). Tabulator, Pfeiltasten und Eingabe funktionieren alternativ zur Maus.

Für den Bau mit Rust 1.100 und den Zielen `x86_64-unknown-linux-gnu` und `x86_64-pc-windows-gnu` zusätzlich zum Godot-Bau die MinGW-Variablen `CARGO_TARGET_X86_64_PC_WINDOWS_GNU_LINKER`, `CC_x86_64_pc_windows_gnu` und `AR_x86_64_pc_windows_gnu` für GCC bzw. ar setzen. Nach dem Signieren des Installationsdokuments erzeugt `python3 Source/next/launcher.py "$ordner" --notes "$hinweise"` beide Startpakete. Erst danach das stabile Dokument erzeugen. Das Bautool prüft den eingebetteten öffentlichen Schlüssel und nimmt die Lizenzangaben und Startanweisungen auf.

Bei einer lokalen Paketprobe `desktop.py --trial` und `launcher.py --rehearsal "$test_pub"` verwenden. Alle drei Testdokumente mit dem getrennten Testschlüssel erzeugen. Nur dieser Launcher kennt `HUMANOIDS_TEST_CHANNEL` (lokaler Paketordner mit `server.json` für die Kompatibilitätsantwort) und `HUMANOIDS_TEST_GAME_CA` für den lokalen Caddy. Für die Windows-EXE unter Wine die entsprechenden Windows-Pfade verwenden.

### Wechsel und Rückkehr ab Launcher 1.0.1

Ein Spielupdate lädt nur das eigene Plattformarchiv zunächst nach `Game/versions/.install/`. Beim Start prüft der Launcher zusätzlich zum Archivplatz eine Reserve von 384 MiB für die entpackten Dateien und 8 MiB für Zustandsdaten. Die Anzeige nennt den Fortschritt. **Abbrechen** stoppt die Übernahme, sobald der laufende Lesezugriff zurückkehrt. Unvollständige Übertragungen verwirft der nächste Start. Die alte Auswahl bleibt gültig.

Die Installation akzeptiert ausschließlich die festen Namen und regulären Dateien des Spielpakets. Das fertige Verzeichnis wird umbenannt. Die Auswahl in `Game/state/active.json` wechselt erst danach durch Ersetzen einer vollständigen Datei. Bei einem noch laufenden Spiel bleibt das Update vorgemerkt. Spiel beenden und den Launcher erneut öffnen. Die aktuelle Version und eine etwaige Rückkehrversion liegen in getrennten Verzeichnissen.

Der Client bestätigt den ersten gezeichneten Titelbildschirm vor der Serveranfrage. Beim nächsten Öffnen prüft der Launcher die Bestätigung. Fehlt sie nach einem Startversuch und ist das Spiel beendet, wird die vorige funktionierende Version wieder ausgewählt. Dieselbe fehlgeschlagene Version wird nicht erneut angeboten. Ein älterer Stand unterhalb der Mindestversion bleibt gesperrt. Die erste Installation ohne Vorgänger kann erneut gestartet werden. Bei einem Fehler hilft `Game/diagnose/spiel.log`. Das Aufräumen erfasst höchstens drei überholte, vom Launcher markierte Spielstände pro Öffnen und lässt unbekannte Dateien und die Einstellungen bestehen.

Bis einschließlich Launcher 1.2.1 gilt der einmalige Übergang. Bei **Neuer Launcher** wird das geprüfte Startpaket in `Releases/` abgelegt. Den Launcher schließen und das neue Startpaket neben den vorhandenen Ordnern `Game/` und `Releases/` entpacken. Die Versionen im Spielordner bleiben erhalten. Bei einem Wechsel von Launcher 1.1 oder älter das Spiel einmal im neuen Ordner installieren. Die ältere Installation bleibt unberührt.

### Automatisches Launcher-Update ab 1.3.0

Den ursprünglichen Dateinamen des Launchers beibehalten. Bei jedem Start prüft er das signierte Angebot. Die letzte Zeile der signierten Hinweise enthält `Humanoids-Launcher: 1.3.0` mit der jeweils angebotenen Version. Das Datenformat bleibt auch für ältere Launcher lesbar. Die Mindestversion `min_launcher` ist unabhängig von der angebotenen Version. Nur ein höherer Launcher-Stand löst den Download des Startpakets für das eigene System aus. Ohne Versionszeile gilt die Mindestversion.

Nach der Prüfung von Größe und Prüfsumme entpackt der Launcher das Paket unter `Game/state/starter/`. Der vorbereitete Launcher übernimmt den Austausch als Hilfsprozess. Er wartet auf die Freigabe der alten Instanz, sichert die bisherigen drei Dateien und startet die neue Fassung am ursprünglichen Ort. Bei einem fehlgeschlagenen Neustart stellt er den vorherigen Stand wieder her und bietet einen manuellen Wiederholungsversuch an. Das laufende Spiel, installierte Versionen, Downloads und Verknüpfungen bleiben erhalten.

## Gemeinsamer Veröffentlichungsentwurf

Die beiden Desktop-Programme und das Webspiel stammen aus demselben Export. Nach dem Signieren des Installationsdokuments und beider stabiler Manifeste den privaten Linux-Stand wie in [Betrieb.md](Betrieb.md) mit den zusätzlichen Optionen `--desktop "$ordner" --notes "$hinweise"` erzeugen. Das Bautool gleicht Version, Commit, Katalog, Protokoll und die Prüfsumme der drei PCK-Dateien ab. Der private Entwurf `release-draft.json` ordnet die zwölf öffentlichen Dateien den Prüfsummen von Server, Panel und Webstand zu. Die Startseite enthält nur die beiden konkreten Downloadlinks und Größen der Startpakete. `/?spielen` startet direkt den Browserclient. Ein roher Entwicklungsexport ohne Desktop-Entwurf öffnet wie zuvor das Spiel. Bei einer lokalen Generalprobe kommt `--rehearsal "$test_pub"` dazu. Deren Entwurf bleibt lokal.

1. Alle Pakete und die beiden öffentlichen Kanaldateien prüfen. `python3 Source/next/github.py "$ordner" --notes "$hinweise" --installation "$paket"` verifiziert den gemeinsamen Stand. Den vollständigen GitHub-Entwurf erst danach mit den zusätzlichen Optionen `--draft --token-file "$zugang"` hochladen. Der Entwurf und der private Linux-Stand haben getrennte Dateilisten. Der Upload enthält je Kanal die beiden Spiele, die beiden Startpakete und die zwei signierten Kanaldateien.
2. Bei einem Protokollwechsel den Betrieb in Wartung nehmen und sichern. Den kommenden Server vorerst nur lokal prüfen. Den geprüften Entwurf wie unten beschrieben veröffentlichen und alle Downloads anonym prüfen. Danach die passende Webversion aktivieren und die neue Protokoll- und Mindestversion mit dem Server freigeben. Solange die bisherigen Clients kompatibel sind, die Mindestversion beibehalten. Bereits offene Tabs bieten bei einem geänderten Webstand das Neuladen an.
3. Bei einer Störung den Spielbetrieb schließen und den letzten kompatiblen Gesamtstand einschließlich Webdateien und Daten zurückholen. Bereits verteilte Dateien und signierte Dokumente derselben Version nie austauschen. Bei einem zurückgezogenen Release den stabilen Kanal auf den letzten funktionierenden Stand setzen und eine korrigierte höhere Version veröffentlichen. Launcher, die die zurückgezogene Version schon gesehen haben, akzeptieren das ältere Online-Angebot nicht. Sie können lokal auf einen noch kompatiblen Vorgänger zurückkehren. Die Korrektur muss auch höher sein als der zurückgezogene Stand.

### Geprüften Entwurf veröffentlichen

Für `entwurf` die numerische ID aus der Ausgabe von `--draft` verwenden. [GitHub Releases](https://docs.github.com/en/rest/releases/releases#update-a-release) schaltet diesen Entwurf mit der Freigabe auf den stabilen Kanal. Das Werkzeug gleicht vorab die Metadaten und alle zwölf Uploads mit dem bestätigten Commit und dem lokalen Paket ab.

~~~bash
python3 Source/next/github.py "$ordner" --notes "$hinweise" --installation "$paket" \
  --publish "$entwurf" --token-file "$zugang"
python3 Source/next/github.py "$ordner" --notes "$hinweise" --installation "$paket" --check-public
~~~

Der zweite Aufruf liest Spiel- und Startpakete über die signierten Versionsadressen sowie das Manifest und seine Signatur über den [Link zum jüngsten Release](https://docs.github.com/en/repositories/releasing-projects-on-github/linking-to-releases). Alle zwölf Größen und SHA-256-Werte müssen stimmen. Bei einem unterbrochenen Aufruf zunächst den Zustand auf GitHub prüfen. Die öffentliche Prüfung ist unabhängig von der Veröffentlichung wiederholbar.

## Desktop-Symbol ab Launcher 1.2.1

Für das neue Würfelsymbol das aktuelle Startpaket neben dem vorhandenen Ordner `Game/` entpacken und **Verknüpfung anlegen** erneut wählen. Unter Linux verweist der Eintrag auf `Game/state/Humanoids.svg`. Unter Windows enthält der Launcher das Symbol in sieben Größen von 16 bis 256 Pixeln. Ein Spielupdate ändert diese Pfade nicht.

Die gemeinsame Vorlage liegt in `Source/launcher/launcher.svg`. Nach einer Änderung aus dem Projektstamm mit `godot --headless --script Source/next/launcher_icon.gd` die ICO-Datei neu erzeugen. Der Windows-Bau bindet sie mit MinGW `x86_64-w64-mingw32-windres` ein.

## Sprache des Launchers ab 1.3.0

Beim ersten Start verwendet der Launcher die Systemsprache. Unter **Einstellungen → Allgemein → Sprache** im Spiel kannst du die Auswahl speichern. Sie gilt beim nächsten Launcherstart auch nach einem Update. Unter Linux liegt die Datei in `$XDG_CONFIG_HOME/Humanoids/language.txt` oder `~/.config/Humanoids/language.txt`, unter Windows in `%APPDATA%\Humanoids\language.txt`. Ohne passende Übersetzung erscheint Deutsch.

Die Texte für Installation, Fortschritt, Selbstaktualisierung und Fehler gehören als einzeilige Gettext-Einträge mit dem Präfix `launcher.` in [den Sprachkatalog](Sprachen.md). Der Rust-Bau bettet sie direkt in beide Programme ein. Der Launcher braucht dafür weder eine vorhandene Spielinstallation noch eine Verbindung zum Server.
