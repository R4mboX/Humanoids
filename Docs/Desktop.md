# R4Craft für Windows und Linux

## Spielarchive ab 0.4.37

Beide x86_64-Pakete enthalten die reguläre Godot-Ausgabe, `R4Craft.pck`, die Versionsangaben in `build.json`, eine kurze Startanleitung und `Lizenzen.txt`. Die PCK-Datei ist identisch mit der des dazugehörigen Webexports. Die [Hinweise von Godot](https://docs.godotengine.org/en/stable/about/complying_with_licenses.html) sind berücksichtigt. Der verwendete Editor liefert den Lizenztext der Engine und die Angaben zu eingebundenen Komponenten. Dazu kommen die MIT-Lizenz von R4Craft und die beiden Schriftlizenzen.

| Ziel | System und Grafik | Start |
| --- | --- | --- |
| Windows x86_64 | Windows 10 oder neuer, OpenGL 3.3, aktueller Grafiktreiber | ZIP entpacken und `R4Craft.exe` öffnen |
| Linux x86_64 | glibc ab 2.34, X11 oder Wayland, OpenGL 3.3 | Mit `tar -xzf` entpacken und `./R4Craft.x86_64` ausführen |

Die Systemangaben sind die unterstützte Zielumgebung. Die [Systemanforderungen der Engine](https://docs.godotengine.org/en/stable/about/system_requirements.html) und die tatsächlich benötigten Bibliotheken der Exporte bilden die Grundlage. Der Linux-Export ist gegen libc und libm gelinkt und lädt Grafik-, Fenster- und Audiotreiber zur Laufzeit. Getestet wird auf Debian mit X11 und unter Wine 10. Das Windows-Paket bleibt eine native EXE. Eine Prüfung auf einem echten Windows-Desktop ist nicht erfolgt. Auf beiden Systemen braucht das Spiel eine Internetverbindung zum Server.

### Persönliche Installation

| Zweck | Linux | Windows |
| --- | --- | --- |
| Stammverzeichnis | `${XDG_DATA_HOME:-$HOME/.local/share}/r4craft` | `%LOCALAPPDATA%\R4Craft` |
| Launcher | `launcher/` | `launcher\` |
| Spiel, je Version | `versions/<Version>/` | `versions\<Version>\` |
| Auswahl und Aktualisierung | `state/` | `state\` |

Die Verzeichnisse gehören der spielenden Person. Groß- und Kleinschreibung und die Anordnung der Dateien innerhalb des Spielarchivs beibehalten. Pfade mit Leerzeichen funktionieren. Godot legt Fensterkonfiguration und Diagnosen im eigenen Benutzerverzeichnis für R4Craft ab. Die persönlichen Spieloptionen bleiben mit dem Konto auf dem Server verbunden. Unter Windows ruft das Spiel die mitgelieferte `R4Vault.exe` für die Anmeldeinformationsverwaltung auf. Unter Linux kann das optionale `/usr/bin/secret-tool` mit einem Secret Service die Sitzung merken. Ohne diese Funktion gilt die Anmeldung nur bis zum Beenden des Programms.

## Bau und Veröffentlichung

Benötigt werden Python 3.13, Git, der [festgelegte Godot-Editor mit Exportvorlagen](Neubau.md) und MinGW-w64 GCC 14-posix. Die Vorlage jedes nativen Clients wird am SHA-256-Wert geprüft. Den Schalter `--trial` nur für lokale Proben benutzen. So markierte Pakete sind von der Veröffentlichung ausgeschlossen.

~~~bash
export MINGW_CC=x86_64-w64-mingw32-gcc-posix
python3 Source/next/desktop.py --tag "v$(cat Source/VERSION)" --output Temp/pakete
~~~

Der Paketbau prüft Spielversion, Protokoll und Katalog sowie den Commit und einen eventuell schon vorhandenen Tag vor und nach den Exporten. Bei einem regulären Bau muss der Arbeitsbaum sauber sein. Der Ausgabeordner muss neu sein. Die Skripte kopieren nur die vorgesehenen Dateien und setzen feste Archivzeiten und Ausführungsrechte. `release.json` dient der lokalen Zuordnung der Pakete zum Git-Stand.

Das Ziel ist [R4mboX/r4craft-web auf GitHub Releases](https://github.com/R4mboX/r4craft-web/releases). Die [Release-API](https://docs.github.com/en/rest/releases/releases) und die [Datei-API](https://docs.github.com/en/rest/releases/assets) sind vom Paketbau getrennt. Das Uploadwerkzeug gleicht den Hauptzweig ab und lädt ausschließlich die ausgewählten Dateien in einen Entwurf. Nach einem Verbindungsfehler können identische Dateien im selben Entwurf weiterverwendet werden. Vor Veröffentlichung müssen Namen, Größe und Prüfsumme jeder hochgeladenen Datei stimmen. Ein normaler Entwicklungspush erzeugt weder einen Tag noch einen stabilen Release.
