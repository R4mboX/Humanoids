# Humanoids Administration

Seit 0.5.14 verwendet die Humanoids Administration das Design **Mondlicht**. Die Navigation zu Status, Spieler, Welten, Wetter, Katalog und Protokoll steht auf breiten Bildschirmen links und auf schmalen Bildschirmen über dem Inhalt. Auf der Statusseite stehen die aktive Welt und die Serveraktionen über den Messwerten. Die Landschaft, die Symbole und die dekorativen Spielerbilder werden lokal ausgeliefert.

## Lokale Anbindung

Der Linux-Dienst `humanoids-control.socket` aktiviert `humanoids-server control` beim ersten HTTP-Aufruf. Ausschließlich das Spielkonto und die Gruppe des Panels dürfen den Socket `/run/humanoids-control.sock` verwenden. Der Verwaltungsdienst besitzt die gleiche Datenberechtigung wie das Spiel und hält eine eigene Sperre für das Auftragsprotokoll. Das Panel erhält nur den Socket. Caddy veröffentlicht keine Verwaltungsroute.

Die Linux-Anbindung unter `Source/rust/src/admin/linux.rs` kennt die Spieleinheit `humanoids-game.service`. Die Regel in `Source/deploy/49-humanoids.rules` gestattet dem Spielkonto nur Start und Stopp dieser Einheit. Ein Neustart besteht aus beiden Schritten. Für die isolierte Probe wählt die lokale Umgebung mit `HUMANOIDS_TEST_INSTANCE` die numerische Instanz einer eigenen Testeinheit. Dienstname, Systembefehl, Dateipfad und SQL lassen sich in keiner Anfrage vorgeben.

## Datenhoheit

Die gestartete Spieleinheit hält die exklusive Sperre der Datenablage. Sie nimmt über `HUMANOIDS_CONTROL` in einem privaten Laufzeitverzeichnis Anfragen der Verwaltung an. Das Spiel übergibt Aktionen an die Spielschleife und bestätigt Speicheraufträge erst nach dem Schreiben. Beim geplanten Stopp werden neue Beitritte gesperrt. Verbundene Spieler erhalten drei Sekunden Vorlauf. Danach sichert die Simulation alle Änderungen und meldet das Ergebnis zurück. Erst dann stoppt systemd den Dienst. Ein expliziter Stopp bleibt über den nächsten Systemstart erhalten. Der Startmodus `--supervised` setzt sowohl den Startwunsch als auch eine aktive Welt voraus.

Nur eine geladene, inaktive oder fehlgeschlagene Einheit kommt für Offlineaufgaben in Betracht. Die Verwaltung prüft den Zustand vor und nach dem exklusiven Öffnen der bestehenden Ablage. Ist der Dienst im Übergang, die Sperre belegt oder ein aktives Spiel nicht erreichbar, scheitert der Auftrag. Die Verwaltung startet in diesem Fall keinen Ersatzschreiber.

## HTTP über den lokalen Socket

| Methode und Pfad | Inhalt |
| --- | --- |
| `GET /v1/status` | Spielzustand, Startwunsch, Welt, Spieler, Sperren, Messwerte und freier Platz |
| `POST /v1/query` | Lesender JSON-Aufruf mit `op` aus `status`, `worlds`, `backups`, `preview`, `chart`, `player_events` |
| `POST /v1/jobs` | JSON mit einer UUID in `id` und dem Befehl in `action` |
| `GET /v1/jobs` | Version der Steuerung und die jüngsten 128 Aufträge, neueste zuerst |
| `GET /v1/jobs/{id}` | Ziel, Zustand, Fortschritt, Zeit und Ergebnis eines Auftrags |

Die Befehle heißen `start`, `stop`, `restart`, `save`, `backup`, `motd`, `message`, `kick`, `recall`, `ban`, `unban`, `offset`, `climate`, `create`, `switch`, `restore` und `delete`. Alle Parameter stehen in `Op` in `Source/rust/src/admin.rs`. Eine Weltersetzung verlangt die aktuelle ID und den exakten bisherigen Namen. Die Wiederherstellung verwendet die UUID eines vorhandenen Sicherungslaufs.

Ein lesender Aufruf auf dem Server geht so.

~~~bash
curl --unix-socket /run/humanoids-control.sock http://localhost/v1/status
~~~

Anfragen sind auf 8 KiB begrenzt. Bis zu acht Abfragen laufen parallel. Die einzige Schreibwarteschlange umfasst einschließlich der laufenden Aktion höchstens zwölf Aufträge. Der Fortschritt bezeichnet Arbeitsschritte. Eine bereits bekannte UUID mit gleichem Inhalt liefert das vorhandene Ergebnis. Abweichender Inhalt ergibt HTTP 409. Bei HTTP 429 ist die Warteschlange voll. HTTP 503 bezeichnet einen nicht verfügbaren Dienst oder eine gesperrte Datenablage, HTTP 504 eine Überschreitung der acht Sekunden für Abfragen.

Die Simulation bekommt drei Sekunden für Kurzbefehle, 30 Sekunden für die Speicherbestätigung und 180 Sekunden für die Sicherung. Ein systemd-Aufruf darf bis zu 90 Sekunden dauern. Bei unklarer Rückmeldung den Zustand und den bisherigen Auftrag prüfen. Unterbrochene Aufträge bleiben nach einem Neustart als Fehler sichtbar. Die Verwaltung führt sie nie automatisch erneut aus. Die atomar ersetzte Datei `control.json` enthält keine Nachrichteninhalte oder Kennwörter. Sie speichert Zeit, Ziel, Aktion, Ergebnis und einen internen Prüfsummenwert für die Wiederholungserkennung. Die Erkennung gilt innerhalb des auf 128 Einträge begrenzten Protokolls.

## Python-Panel ab 0.4.34

Das Panel läuft als `humanoids-panel`. Es erhält nur die private Verbindung auf TCP 4070 von systemd und verwendet HTTPX mit einem Unix-Socket zur Rust-Steuerung. Spiel und Anmeldung laufen unabhängig vom Panel. Die Verzeichnisse der Datenablage, des internen Steuersockets und der Zugangskonfiguration sind für den Paneldienst ausgeblendet. In den Dienst gehören ausschließlich `ADMIN_HOST` und `ADMIN_PEERS` aus der bestehenden privaten Konfiguration. Die Zugangsbegrenzung über die private Netzverbindung bleibt bestehen.

Das Panel prüft Quellnetz, lokalen Socket, Host und bei Änderungen den exakten Ursprung der eigenen Seite. Es berücksichtigt keine weitergeleitete Clientadresse. Außer bei **Wetter ändern** zeigt es vor der Ausführung Ziel und Parameter zur Bestätigung an. Die Bestätigung gilt fünf Minuten für dieselbe Quelladresse und denselben Panelprozess. Die Auftragskennung bleibt bei erneutem Absenden desselben Formulars gleich. Bei Verbindungsverlust zuerst unter **Protokoll** nachsehen.

**Status** zeigt getrennt, ob die Steuerung erreichbar ist und ob das Spiel läuft. Tickzeit und Ping sind in Millisekunden angegeben. Die Speicherdauer erfasst den letzten bestätigten Schreibvorgang. **Spieler** fasst Nachrichten, Begrüßung und Moderation zusammen. Das Zurückholen sucht einen freien Ort am Einstieg und erhält den Fortschritt. Bei einer Sperre wird die Anmeldung ungültig. Eine einfache Trennung erlaubt einen erneuten Beitritt.

Für einen lokalen Test mit einem bereits eingerichteten isolierten Steuersocket unter `Temp/` die folgenden Befehle mit Python 3.13 auf Linux x86_64 ausführen. Die Schriften und das Titelbild kommen aus den vorhandenen Godot-Ressourcen.

~~~bash
python3 -m venv Temp/panel-env
Temp/panel-env/bin/python -m pip install --only-binary=:all: --require-hashes -r Source/panel/requirements.txt
HUMANOIDS_PANEL_SOCKET="$PWD/Temp/control.sock" HUMANOIDS_PANEL_TEST_PORT=18470 PYTHONPATH=Source Temp/panel-env/bin/python -B -m panel
~~~

Die Testadresse ist `http://127.0.0.1:18470`. Die Portwahl ist auf Loopback beschränkt. Für eine private Netzadresse ist die Systemeinheit mit der vorhandenen Schnittstellenbindung erforderlich.

## Spielerprotokoll

Unter **Protokoll** zeigt **Alle** Verwaltungsaufträge und Spielerereignisse nach Zeit sortiert. **Verwaltung** und **Spieler** trennen die beiden Verläufe. Die Zeiten gelten für Berlin. Ab 0.5.5 hält die Kontendatenbank separat die letzten 500 Spielerereignisse vor. Die lokale Abfrage `player_events` liefert nur Zeitpunkt, Spielername und Aktion.

Erfasst werden Kontoerstellung, erfolgreiche An- und Abmeldung, Kennwortänderung, abgeschlossene Rücksetzung, Sperre und Entsperrung. Eine erneute Anmeldung beendet die vorige Sitzung. Eine erzwungene Abmeldung steht im Protokoll, wenn eine Sitzung widerrufen wurde. Eine getrennte Spielverbindung bei weiter gültiger Anmeldung erzeugt keinen Abmeldeeintrag.

## Welten und Wetter

**Welten** zeigt bei der aktiven Welt und den gespeicherten Welten die jeweilige Generatorversion. Seit 0.7.28 verwenden Vorschau und neue Welten Generator 13. Totholz kommt seit Generator 10 halb so häufig vor wie in Generator 9. Generator 11 ergänzt Kupfer und Eisen, Generator 12 Dolomit und Generator 13 verzweigte Höhlen. Die Welt [Lichttal mit 0.7.29](#lichttal-mit-0729) verwendet Generator 13. Die Biome haben bei gleichem Maßstab ungefähr die doppelte Fläche wie mit Generator 2. Für den Vergleich ganzer Regionen eignet sich die Übersicht mit 2.064 oder 4.128 Blöcken. **Seed übernehmen** übernimmt den Seed der aktiven Welt. Bei älteren Welten ergibt das eine andere Landschaft. Identische Landschaften erfordern dieselbe Generatorversion, denselben Seed, Maßstab und Meeresspiegel.

1. Wähle **Zufälliger Seed** oder gib einen Seed ein. Unter **Startgebiet** bevorzugt **Flachland** eine Wiese mit 25 × 25 trockenen Blöcken auf exakt gleicher Höhe. Einzelne Bäume sind möglich. **Nähe zum Ursprung** sortiert die Vorschläge nach ihrem Abstand zu X/Z 0/0.
2. **Vorschau laden** zentriert die Karte auf den ersten Vorschlag. Die Übersicht reicht von 129 bis 4.128 Blöcken. Große Ausschnitte zeigen auch schmale Wasserläufe vereinfacht. Für eine blockgenaue Prüfung 129 Blöcke wählen. Die Umrandung zeigt die Baufläche, sofern sie bei dieser Vergrößerung gut sichtbar ist.
3. Wähle einen der bis zu vier Einstiege oder klicke auf die Karte. Der orange Punkt markiert die Auswahl. Beim Ziehen bleibt sie erhalten. Neben der Karte stehen Biom, geprüfte Baufläche, Höhenunterschied in Blöcken sowie die Koordinaten von Totholz, Beeren und Wasser. Jeder gültige Einstieg hat eine freie, ebene Mitte von 3 × 3 Blöcken und Wege von höchstens 24 Schritten zu allen drei Ressourcen. Fehlt eine große Flachlandwiese, zeigt die Vorschau einen Hinweis und verfügbare Alternativen.
4. Gib den Weltnamen ein und bestätige bei einem Wechsel die bisherige Welt. Prüfe Seed, Generatorversion und Einstieg. Der Server prüft Version und Startplatz unmittelbar vor der Erstellung erneut.

**Mit neuem Zufallsseed neu erzeugen** öffnet eine Vorschau mit dem bisherigen Namen, Maßstab und Meeresspiegel. Bis zur Bestätigung bleibt die laufende Welt unverändert. Seed und Einstieg der Vorschau gelten für die neue Welt. Diese erhält eine eigene ID und beginnt mit leeren Inventaren, ohne bisherige Bauwerke und ohne weltgebundenen Fortschritt. Die alte Welt bleibt unter ihrer bisherigen ID ladbar. Konten und Einstellungen gelten weiter.

**Entladen** informiert die Spieler, speichert den Stand und beendet das Spiel. Unter **Aktive Welt** steht dann „Keine Aktiv“. Unter **Gespeicherte Welten** aktiviert **Welt laden** die gewählte ID mit ihren Bauwerken und Spielerständen. Lief das Spiel vor dem Entladen, startet es wieder. Ein ausdrücklich gestoppter Server bleibt gestoppt.

Bei einem direkten Wechsel den bisherigen Weltnamen eingeben und auf der Bestätigungsseite die Welt-ID prüfen. Der Server vergleicht beides vor der Ankündigung und im Stillstand erneut unter der Datensperre. Vor dem Ersetzen legt er eine Sicherung an. Andere Welten bleiben über **Gespeicherte Welten** erreichbar. **Welt löschen** entfernt die aktive Welt nach der Sicherung und hält das Spiel an. **Welt wiederherstellen** erzeugt eine Kopie mit neuer ID und übernimmt die Konten des laufenden Betriebs. Scheitert der Wechsel, setzt die Steuerung Weltverweis und Startwunsch zurück. Kann sie den vorherigen Betrieb nicht bestätigen, bleibt der Fehler im Protokoll sichtbar.

**Wetter** verwendet die Serverkarte mit 41 × 41 Zellen mit anfangs 64 Blöcken je Zelle. Das Mausrad zoomt am Zeiger zwischen 8 und 256 Blöcken je Zelle. Ziehen verschiebt die Karte, ein Klick zentriert den Ort. Karte, Koordinaten und Vorhersage aktualisieren sich gemeinsam. Die Windpfeile weisen in Strömungsrichtung. Unter **Temperatur** wechselt die Farbskala.

Wähle unter **Wettersteuerung** die Wetterart und das Tempo. **Wetter ändern** sendet beide Werte mit einem Klick an den Server. Der Kartenausschnitt bleibt erhalten. Der Auftragsstatus erscheint über der Karte. Die separate Schaltfläche **Automatik · 1×** setzt das Wetter nach Bestätigung auf den normalen Verlauf zurück. **Spielzeit verschieben** erfordert ebenfalls eine Bestätigung und ist unabhängig vom Wettertempo.

**Katalog** liest die mitgelieferte Datei `contracts/catalog.json`. Blockbilder, Suche nach Name oder ID, Rezepte und Forschung sind auch bei gestopptem Server verfügbar. Die Bilder entsprechen den Symbolen im Spiel. Öffne eine Karte per Klick oder Eingabetaste, um Stapelgröße und Platzierbarkeit zu sehen. Bei abbaubaren Blöcken zeigt die Detailansicht die Ausbeute und die Schlagzahl für jedes erlaubte Werkzeug. Mit Esc kehrst du zur ausgewählten Karte zurück.

## Sicherung und lokale Kontowartung

Bei laufendem Spiel sichert Rust beim ersten fälligen Start und danach alle sechs Stunden. Bei gestopptem Spiel prüft `humanoids-backup.timer` stündlich, ob eine Sicherung fällig ist. Die letzte automatische Sicherung gilt für beide Wege. Das Panel muss dazu weder laufen noch geöffnet sein. Im Archiv steht „Vollständig“ für vorhandene Manifeste und passende Dateigrößen. Die Wiederherstellung verifiziert zusätzlich Prüfsummen, Schemas und Zuordnung der Datenbanken.

Für die folgenden Befehle das Spiel über das Panel stoppen, danach Verwaltungs-Socket und -Dienst sowie Sicherungszeitgeber anhalten. Das Beispiel verwendet den [Hostpfad von Lichttal](Betrieb.md#dienste). Innerhalb der drei Dienste ist dieselbe Ablage als `/var/lib/humanoids` eingebunden. Die Befehle als Eigentümer der Ablage ausführen.

~~~bash
server=/opt/humanoids/current/bin/humanoids-server
export HUMANOIDS_DATA=/var/lib/humanoids
"$server" world-info
"$server" backup
~~~

`reset NAME` erzeugt einen einmaligen Code für zehn Minuten. Die Ausgabe nur der betroffenen Person nach Identitätsprüfung zugänglich machen. `logout NAME` beendet die Sitzung. `ban NAME STUNDEN GRUND` setzt eine zeitliche Sperre und `unban NAME` entfernt sie. Den gemeinsamen Zugang getrennt von den Konten aufbewahren. Keinen Code oder Zugang in ein Protokoll übernehmen.

Für einen **vollständigen Wiederanlauf** den Ordner einer zusammengehörigen Sicherung und ein noch nicht vorhandenes Ziel im selben Dateisystem wie die künftige Ablage auswählen. Das übergeordnete Verzeichnis muss beschreibbar sein. Die bestehende Ablage einschließlich Journalen separat erhalten.

~~~bash
"$server" restore-full "$kopie" "$neues_ziel"
HUMANOIDS_DATA="$neues_ziel" "$server" world-info
~~~

Die vollständige Kopie enthält den Kontenstand und gegebenenfalls die aktive Welt des Sicherungszeitpunkts. Vor Umschalten der Einbindung die Version, Eigentumsrechte und den Weltverweis prüfen. Zugangskonfiguration, Sicherungsarchiv und weitere Welten bleiben separat. Die neue Kopie startet ausdrücklich gestoppt und ohne frühere Sitzungen. Nach den Arbeiten die Verwaltungs-Sockets und den Sicherungszeitgeber starten, die Welt im Panel prüfen und das Spiel gezielt freigeben.

## Lichttal mit 0.7.29

Seit dem 16. Dezember 2026 ist Lichttal mit der ID `de18c3ab-2cbe-4f45-8ba8-c7d772a29807` aktiv. Die Welt wurde mit Generator 13, Zufallsseed `12419995`, Maßstab 1 und Meeresspiegel 28 angelegt. Die geprüfte Startfläche liegt bei X/Y/Z −447,5 / 31 / −135,5. Der erste Vorschlag hat eine ebene Baufläche von 25 × 25 Blöcken. Totholz liegt bei X/Z −451 / −128, Beeren bei −445 / −137 und Wasser bei −449 / −116.

Vor dem Wechsel war Lichttal mit der ID `de0cc974-6a72-4572-a493-f049ba39d13a` aktiv. Diese Welt bleibt mit Generator 9 und Seed −571404250 separat ladbar. Die Sicherung unmittelbar vor dem Wechsel trägt die ID `4384dd90-034f-42ae-857c-83c86a0a92e2`. Beim Laden immer die Welt-ID prüfen, da mehrere Welten Lichttal heißen. Konten und Einstellungen gelten weiterhin. Die neue Welt beginnt mit eigenen Inventaren, Bauwerken, Erkundung und Fertigkeiten.
