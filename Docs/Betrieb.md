# Humanoids betreiben

Seit 0.5.17 ist [humanoids.r4server.eu](https://humanoids.r4server.eu) die Hauptadresse. Die bisherige Domain leitet Seitenaufrufe einschließlich Pfad und Abfrage weiter. Für laufende Clients bleiben versionierte Webdateien, API und WebSocket unter ihrer bisherigen Adresse verfügbar. Beide Hosts verwenden dieselbe Simulation. Hinweise zur [Umstellung und Rückkehr](Namenswechsel.md).

Alle Shell-Beispiele beginnen im Projektstamm auf dem Linux-Server. Wartungsbefehle brauchen lokale Administratorrechte. Der Entwicklungsbetrieb ist in [Entwicklung.md](Entwicklung.md) beschrieben.

## Eigene Server in der Serverliste

Ab 0.7.49 akzeptiert die Serverliste IP-Adressen und Hostnamen mit optionalem Port. Beispiele sind `spiel.example.org`, `192.168.1.20:8443` und `[2001:db8::1]:8443`. Standard ist Port 443. Für den gewählten Namen oder die IP muss ein vertrauenswürdiges TLS-Zertifikat gelten. Eine IP-Adresse muss als IP im Zertifikat eingetragen sein.

Setze `GAME_ORIGIN` auf die öffentliche HTTPS-Adresse einschließlich eines abweichenden Ports, ohne abschließenden Schrägstrich. Liefere den passenden Webclient unter `/?spielen` aus. Leite auf demselben Ursprung `/api/*` über HTTPS und `/play` mit WebSocket-Upgrade über WSS an den Spielserver weiter. Für den Beitritt muss eine Welt aktiv sein.

Im Browser wechselt die Seite beim Start zum Zielserver. Die Serverliste bleibt pro Website gespeichert. Die Zurück-Funktion führt zur ursprünglichen Liste. Der Client übergibt keine Anmeldedaten in der Adresse. Unterschiedliche Ports verwenden getrennte Sitzungsnamen. Browser senden Cookies jedoch hostweit. Betreibe deshalb Server verschiedener Betreiber unter getrennten Hostnamen.

Beim Löschen eines Kontos entfernt der Server die Kontodaten und bereinigt die Charaktere in allen Welten. Nach einer Unterbrechung setzt er die Bereinigung beim nächsten Start fort. Bestehende Sicherungen unterliegen weiter der Aufbewahrungsfrist. Beachte bei einer Wiederherstellung, dass eine ältere Sicherung bereits gelöschte Konten enthalten kann.

## Linux-Betrieb ab 0.4

Seit dem [Weltwechsel mit 0.4.44](Wechsel.md) betreibt der Rust-Server Lichttal für Browser, Windows und Linux. Die Dienstvorlagen stehen in `Source/deploy/`. Der [vorige Gesamtstand](Betrieb-0.3.md) bleibt für eine Rückkehr separat erhalten.

| Zugang | Aufgabe | Reichweite |
| --- | --- | --- |
| TCP 80 | Caddy, Weiterleitung auf HTTPS und Zertifikatserneuerung | Öffentlich |
| TCP 443 | HTTPS für Webdateien und Konten, WSS für `/play` | Öffentlich |
| TCP 4071 | Rust, nur `127.0.0.1:4071`, Caddy leitet `/api/*` und `/play` weiter | Nur Loopback |
| TCP 4070 | Privates Python-Panel an der bisherigen IPv4-Adresse, Gerät und Quellnetze eingeschränkt | Privates Netz |
| `/run/humanoids-control.sock` | HTTP über Unix-Socket zwischen Panel und Verwaltung | Auf dem Host |
| `/run/humanoids-game/control.sock` | Rust-Steuerung und Spiel | Nur Spielkonto |

Für die Desktop-Downloads ist ausgehendes HTTPS erforderlich. Es gibt keinen zusätzlichen öffentlichen Anschluss und kein eingehendes UDP. Caddy nutzt HTTP/1.1 und HTTP/2. Der Webclient startet mit WebGL 2 ohne Threads. Er braucht keine Freigabe für gemeinsam genutzten Speicher.

### Paket erstellen und bereitstellen

Auf dem Buildhost den regulären Godot-Webexport ohne Messdaten und die Linux-Binärdatei derselben Version erzeugen. Das Paket ist für Debian mit Python 3.13 auf x86_64 ausgelegt. Das Beispiel setzt eine Python-Umgebung mit pip, den Serverpfad in `server`, den neuen Zielpfad in `paket`, den [signierten Desktop-Stand](Desktop.md) in `ordner` und die zugehörigen Versionshinweise in `hinweise` voraus. Die Paketversionen und die Hashes der Wheels sind festgelegt.

~~~bash
python3 -m pip download --only-binary=:all: --require-hashes -r Source/panel/requirements.txt --dest Temp/wheels
python3 Source/next/release.py assemble --server "$server" --web Temp/v04/build/web --wheels Temp/wheels --target "$paket" \
  --desktop "$ordner" --notes "$hinweise"
python3 Source/next/github.py "$ordner" --notes "$hinweise" --installation "$paket"
~~~

Der neue Zielordner enthält `bin/`, `contracts/`, `panel/`, `python/`, `deploy/`, `web/` und `VERSION`. Darin liegen weder Datenablage noch Zugang oder Sicherungen. Für den Betrieb genügen die enthaltenen Programme, Systembibliotheken, Python 3.13, Zeitzonendaten, systemd, Polkit und Caddy. Der Runtime-Pfad des Panels verwendet das mitgelieferte Python-Verzeichnis. Ein Node-Prozess, npm und der Godot-Editor entfallen.

Den vollständigen privaten Stand unter `/opt/humanoids/releases/` ablegen. Bei gestoppten Diensten `/opt/humanoids/current` über einen temporären Link und Umbenennen auf diesen Stand setzen. Die öffentliche Ausgabe ist getrennt und wird bei der Freigabe so aktiviert.

~~~bash
python3 Source/next/release.py activate-web "$paket" /opt/humanoids/web
~~~

Die Aktivierung prüft zuerst alle Webdateien und legt sie unter `v/<Version>-<Prüfsumme>/` ab. Erst danach wird die Startseite atomar ersetzt. Sie darf nicht im Cache verbleiben. Der darin festgelegte Basispfad gilt auch für WASM, PCK und Audio-Worklets. Ein alter Tab kann sein Paket weiterladen. Er zeigt nach Rückkehr in den Vordergrund oder der nächsten Versionsabfrage einen Hinweis zum Neuladen. Weitere Aktivierungen räumen unveränderte, seit mehr als 48 Stunden abgelöste Pakete auf. Für die Rückkehr lässt sich die frühere Ausgabe mit demselben Befehl aktivieren.

### Dienste

`systemd-sysusers - < Source/deploy/humanoids.sysusers` legt fehlende Dienstkonten an. `humanoids-game.service`, `humanoids-control.service` und `humanoids-backup.service` laufen als `humanoids`. Alle drei Dienste verwenden dieselbe Ablage unter `/var/lib/humanoids`. Das Verzeichnis im Eigentum des Spielkontos hat Modus 0700. `Data/` im Projekt enthält den stillgelegten Stand 0.3.29.

Ab 0.5.19 ist die Registrierung öffentlich. Spieler melden sich direkt mit ihrem Konto an. Auch ältere kompatible Clients erhalten beim Statusabruf die Freigabe zur Kontoanmeldung. Die Spiel-Unit benötigt kein gemeinsames Passwort mehr. Beim Wechsel die aktualisierte Unit installieren, frühere Ergänzungen für das gemeinsame Zugangspasswort deaktivieren und systemd neu laden. Die Humanoids Administration behält ihren eigenen Zugang. Die Polkit-Regel gestattet dem Spielkonto nur Start und Stopp von `humanoids-game.service`.

Das Panel läuft als `humanoids-panel` und nutzt den privaten Socket und die bisherigen Werte für `ADMIN_HOST` und `ADMIN_PEERS`. Caddy läuft als `humanoids-web` und verwendet den bisherigen Zertifikatsspeicher. Er liefert ausschließlich die Startseite und die versionierten Assets aus. Ein geplanter Stopp speichert den Zustand und lässt Titel und Verwaltung erreichbar. Caddy beantwortet Anfragen an das gestoppte Spiel mit HTTP 503 und einer Wartungsmeldung. Die Spieleinheit startet nach einem Fehler erneut, sofern Startwunsch und aktive Welt vorliegen. Verwaltungs- und Panel-Socket sowie der Sicherungszeitgeber bleiben unabhängig aktiv. Bedienung und Sicherungen sind in [Verwaltung.md](Verwaltung.md) beschrieben.

### Dienstfolge und Kontrolle

Vorlagen für die Units und die Polkit-Regel aus dem vollständigen Paket installieren. Die Socket-Vorlage der Verwaltung lokal auf die bisherige private Adresse und Schnittstelle anpassen. Die bestehenden Hostwerte in `/etc/humanoids/admin.env` getrennt aufbewahren. Die drei Einheiten mit Datenzugriff müssen dieselbe 0.4-Ablage sehen. Zur Verwaltung gehören `humanoids-control.socket`, der bei Bedarf gestartete Steuerdienst und `humanoids-admin.socket` mit dem zugehörigen Python-Dienst.

~~~bash
systemctl daemon-reload
systemctl enable --now humanoids-control.socket humanoids-admin.socket
systemctl enable humanoids-game.service humanoids-web.service
systemctl start humanoids-game.service humanoids-web.service
curl --fail --unix-socket /run/humanoids-control.sock http://localhost/v1/status
~~~

Der Start mit `--supervised` beachtet den gespeicherten Startwunsch. Bei einer frischen Welt oder nach einer vollständigen Wiederherstellung im privaten Panel **Spiel starten** wählen. Das Panel arbeitet unabhängig davon, ob das Spiel läuft. Ein manuelles Stoppen über das Panel bleibt auch nach einem Neustart des Hosts wirksam.

Sobald die Spieluhr läuft, den Sicherungszeitgeber einschalten und die öffentliche Version prüfen. So enthält bereits die erste automatische Sicherung den Startzeitpunkt der Welt.

~~~bash
systemctl enable --now humanoids-backup.timer
curl --fail https://humanoids.r4server.eu/api/compatibility
~~~

Version der Seite mit `/opt/humanoids/current/VERSION`, Ausgabe von `bin/humanoids-server --version` und `/api/compatibility` vergleichen. `/api/status` meldet Welt-ID, Tick, Bestätigung der letzten Speicherung und Wartungszustand. Beim Start mit einem Testkonto die WebSocket-Verbindung über `/play`, den Einstieg und eine erneute Anmeldung kontrollieren. Für die Fehlersuche eignen sich `systemctl status` und `journalctl -u` für die betroffene Einheit. Keine Zugangsdaten, Sitzungen oder Einmalcodes in Ausgaben kopieren.

## Aktualisierungen

Für jeden Stand einen eigenen Release-Ordner verwenden. Den [gemeinsamen Entwurf und die Reihenfolge der Freigabe](Desktop.md#gemeinsamer-veröffentlichungsentwurf) beachten. Bei unverändertem Protokoll und passender Mindestversion funktionieren ältere Wartungsstände weiter. Der Browser bietet ein Neuladen an. Windows und Linux nutzen den Humanoids-Kanal. Ab dem ersten stabilen Release nach 0.7.65 genau sechs eigene Downloads prüfen (je zwei Spiel- und Startpakete, Manifest und Signatur). Die von GitHub erzeugten Quellcodearchive zählen separat. R4Craft-Launcher benötigen den [manuellen Wechsel](Namenswechsel.md). Die frühere Webadresse bleibt erreichbar. Anleitungen und Betriebskonfigurationen mit derselben Spielversion archivieren. Wenn sich die Caddy-Konfiguration ändert, vor dem Neustart mit `/opt/humanoids/caddy validate --config /etc/humanoids/Caddyfile --adapter caddyfile` prüfen.

Bei 0.5.4 stammt der Anmeldehinweis vom Rust-Server. Er wurde nach der Veröffentlichung für die laufende Welt korrigiert. Der private Stand `0.5.4-notice` führt in `release-draft.json` den Quellstand des Servers unter `server_commit`. Das Feld `commit` bezeichnet weiter den unveränderten Clientstand vom Tag `v0.5.4`. Bei einem erneuten Bau des Servers den korrigierten Stand verwenden. Der ältere Servertext kündigt noch den Weltwechsel aus 0.4 an.

Mit 0.7.29 enthält der private Stand `0.7.29-katalog` eine Korrektur der Humanoids Administration für die Platzierbarkeit und die Ausbeute beim Abbau. In `release-draft.json` bezeichnet `panel_commit` den Quellstand der Administration. Spielserver, Webdateien und signierte Downloads entsprechen weiterhin dem Tag `v0.7.29`.

## Daten, Sicherungen und Rückkehr

- Die Kontoablage heißt `server.sqlite`. Zur aktiven Welt gehört `worlds/<Welt-ID>.sqlite`. Beide Datenbanken verwenden Schema 1 mit getrennten Anwendungskennungen. Die Sicherungsmanifeste haben Format 1 und enthalten bei aktiver Welt die Generatorversion. Der Rust-Server hält die exklusive Sperre der Ablage. Das Panel erteilt Aufträge über den lokalen Steuerdienst. Es öffnet keine Datenbank selbst.
- Seit 0.7.8 verwenden neue und ausdrücklich neu erzeugte Welten Generator 10 mit halbierter Totholzdichte. Mit 0.7.28 erzeugt Generator 13 verzweigte Höhlen, Metallvorkommen und Dolomit. Bereits angelegte Welten mit Generator 1 bis 12 behalten ihre Version, auch für neu erkundete Chunks. Laden und Wiederherstellen übernehmen die gespeicherte Version. Vor einer Rückkehr zu älterer Software deren Unterstützung für alle gespeicherten Generatorversionen prüfen. Die Generatornummer einer Welt nie von Hand ändern.
- Bei laufendem Spiel speichert die Simulation Änderungen regelmäßig und wartet beim Verlassen und Herunterfahren auf die Bestätigung. Bei Speicherfehlern bleibt das Spiel in Wartung. Freien Platz und Journal prüfen und vor einer Reparatur die vollständige Ablage mit den SQLite-Journalen getrennt sichern.
- Alle sechs Stunden ist eine automatische Sicherung fällig. Im Stillstand prüft der Timer stündlich, ob sie gebraucht wird. Manuelle Sicherungen und Kopien vor einem Weltwechsel bleiben getrennt von der begrenzten automatischen Aufbewahrung. Vollständige Sicherungsordner mit Manifesten auf einen unabhängigen Datenträger übernehmen. Den separaten Zugang und die lokalen Betriebsdateien zusätzlich schützen.
- Für eine einzelne Welt im Panel **Welten & Sicherungen** öffnen und die Wiederherstellung mit dem aktiven Weltnamen bestätigen. Der Dienst legt eine neue Welt-ID an. Die Kontodaten bleiben erhalten.
- Für eine vollständige Rückkehr zum Sicherungszeitpunkt zunächst alle schreibenden Dienste anhalten. Nach der [Anleitung zur Wiederherstellung](Verwaltung.md#sicherung-und-lokale-kontowartung) mit `restore-full` in ein neues Verzeichnis zurücklesen. Die Wiederherstellung prüft Versionen, ID-Zuordnung, Integrität und Prüfsummen. Sitzungen und Einmalzugänge werden entfernt. Erst danach die Dienste mit der neuen Einbindung und einem passenden Programmstand starten.
- Für eine Rückkehr **über den Weltwechsel hinweg** die 0.4-Ablage mit ihrem Programmstand sichern. Spiel, Verwaltung, zugehörige Sockets und Sicherungszeitgeber stoppen. Den vorherigen Gesamtstand mit seinen eigenen Diensten, Laufzeitdateien, Caddy-Regeln und den unverändert erhaltenen 0.3-Daten reaktivieren. Anmeldung und Beitritt kontrollieren. Die beiden Generationen bleiben getrennt. Änderungen seit dem Wechsel werden nicht automatisch zusammengeführt.

## Probe vor der Freigabe

In der getrennten 0.4.42-Probe wurden fünf Konten auf dem archivierten 0.3.29-Server angelegt. Der Import übernahm Konten, eine gespeicherte Einstellungsauswahl und eine gültige Sperre, verwarf alte Sitzungen und startete mit leerer Welt. Die Testwelt war gleichzeitig über Chromium, Linux und Windows unter Wine erreichbar. Nach einem Verbindungsabbruch und mehreren Neustarts blieben Gegenstände und Aufträge erhalten. Ein gemeinsames Konto fand nach der Wiederherstellung seine Werkbank und sein Werkzeug auf allen drei Plattformen. Der getrennte 0.3.29-Stand konnte anschließend mit seinen eigenen Daten wieder gestartet werden.
