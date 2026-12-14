# R4Craft betreiben bis 0.3.29

Alle Shell-Beispiele beginnen im Projektstamm auf dem Linux-Server. Wartungsbefehle brauchen lokale Administratorrechte. Der Entwicklungsbetrieb ist in [Entwicklung.md](Entwicklung-0.3.md) beschrieben.

## Dienste und Netzwerk

| Dienst | Aufgabe |
| --- | --- |
| `r4craft-web.service` | Caddy liefert ausschließlich `/opt/r4craft/current/dist/web/` aus. HTTP wird auf [HTTPS](https://r4craft.r4server.eu) umgeleitet. Caddy bezieht und erneuert das Zertifikat selbst. |
| `r4craft.service` | Spiel und Konten. Nur über den lokalen Port 4071 für Caddy erreichbar. Beim Hochfahren prüft `boot.js`, ob eine Welt aktiv ist und ihr letzter gewünschter Zustand „Start“ lautet. |
| `r4craft-admin.socket`, `r4craft-admin.service` | Das Panel nutzt ausschließlich die konfigurierte private Schnittstelle auf TCP 4070. Bei gestopptem Spiel laufen Panel und Webserver weiter. |

Öffentlich werden TCP 80 und 443 gebraucht. DNS A und AAAA verweisen auf die öffentlichen Adressen des Servers. Der Proxy leitet nur `/api/*` und `/play` an den lokalen Spielserver und überschreibt die Clientadresse. Bei Wartung bleibt die Titelseite erreichbar.

Die Vorlagen stehen in `Source/ops/`. Node.js liegt unter `/opt/r4craft-node/`, Caddy unter `/opt/r4craft/caddy`. Die Dienstnutzer heißen `r4craft` und `r4web`. Das Spiel hat Schreibrechte im Datenverzeichnis. Die Polkit-Regel erlaubt dem Panel Start und Stopp der einen Spieleinheit. Beide Anwendungsdienste binden den absoluten Projektpfad von `Data/` per `BindPaths` in ein eigenes `/var/lib/r4craft` ein. Die lokalen Ergänzungen liegen unter `/etc/systemd/system/r4craft*.service.d/`.

- `/etc/r4craft/game.env` enthält `GAME_ORIGIN=https://r4craft.r4server.eu`, `TRUST_LOCAL_PROXY=1` und den Pfad `PASS_FILE=/run/credentials/r4craft.service/access`. Nur der Spielserver erhält den Zugangshash per systemd `LoadCredential=access` aus `Safe/r4craft-access.argon2`.
- `/etc/r4craft/admin.env` enthält die private IPv4-Adresse in `ADMIN_HOST` und die erlaubten Quellnetze in `ADMIN_PEERS` als durch Kommas getrennte CIDR-Liste. Diese müssen zum WireGuard-Routing passen. Die Socket-Vorlage lokal mit genau dieser Adresse und dem passenden Schnittstellennamen ausfüllen. Die Bindung an das Gerät bleibt aktiv. IPv6 ist für das Panel abgeschaltet.
- Das Panel hat kein Passwort. Die Adresse `http://<private IPv4>:4070` ist für berechtigte Geräte über die private Verbindung vorgesehen. Keine öffentliche Weiterleitung einrichten. Fehlt der private Weg, die Schnittstelle, die Route und die tatsächliche Quelladresse kontrollieren. Bei einer Änderung Socket und Panel gemeinsam stoppen, die lokalen Einstellungen ändern und nach `systemctl daemon-reload` den Paneldienst starten.
- `systemctl status r4craft r4craft-admin r4craft-web` zeigt den Betriebszustand. Für die letzten Fehler `journalctl -u r4craft -u r4craft-admin -u r4craft-web -n 80` verwenden. Die Einheiten begrenzen die Protokollrate. Das Panel hält 500 Verwaltungseinträge vor.

## Verwaltung

Das Panel öffnet **Status** mit der Serversteuerung und den Bereichen **Spielbetrieb**, **Welt & Sicherungen** und **Protokoll**. Unter **Wetter** findest du Wetterkarte, Ortsvorhersage und Wettersteuerung. Unter **Blöcke** kannst du nach Namen oder ID suchen. Die Liste enthält auch natürlich vorkommende und nicht platzierbare Blöcke. **Rezepte** zeigt ausschließlich Craftingrezepte. **Forschungen** bleibt leer, bis das Spiel Forschungen enthält. Alle drei Listen werden aus den Spieldaten der installierten Version erstellt.

## Zugang und Konten

**Zugangspasswort wechseln.** Im Panel den Spielserver stoppen. Danach auf dem Server `Source/ops/maintenance.sh access` ausführen und das neue Passwort zweimal verdeckt eingeben. Das Werkzeug speichert den Argon2id-Hash und löscht ausstehende Zugangsfreigaben. Den Server im Panel starten, anschließend in einem privaten Browserfenster prüfen. Ein Client-Build entfällt. Persönliche Passwörter und bereits bestehende Kontositzungen bleiben erhalten.

**Vergessenes Kontopasswort.** Identität außerhalb des Spiels klären. `Source/ops/maintenance.sh reset SPIELERNAME` gibt einen einmal gültigen Code für zehn Minuten aus. Den Code nur der betroffenen Person mitteilen. Der neue Code ersetzt einen früheren. Nach dem Zurücksetzen werden bestehende Kontositzungen beendet.

### Uhr und Wetter

Unter **Status** stehen Serverzeit, Zeitversatz und Spielzeit nebeneinander. Einen Wert zwischen −23:59 und +23:59 in Stunden und Minuten eingeben und übernehmen. **Zurücksetzen** setzt den Versatz auf null. Die Änderung wirkt sofort auf Tageslicht, Uhr und Musik.

Der erste Start einer Welt legt Tag 1 fest. Um Mitternacht in Berlin steigt die Tageszahl und die Jahreszeit wechselt, unabhängig vom eingestellten Zeitversatz. Auch während einer Serverpause verstrichene Kalendertage zählen beim nächsten Start mit. Bei der Zeitumstellung dauert eine Jahreszeit 23 oder 25 Stunden. Neue Welten beginnen im Frühling. Bestehende Welten behalten bei der Umstellung auf den neuen Kalender ihre laufende Saison bis Mitternacht.

**Wetter** zeigt Fronten oder Temperaturen auf einer Fläche von 2.624 × 2.624 Blöcken. Ein Klick zentriert die Karte auf dem gewählten Ort. Die Pfeile weisen in Zugrichtung des Windes. Die Ortsvorhersage berücksichtigt den aktuellen Wettermodus und das gewählte Tempo. Die Zeitangaben gelten in echten Minuten.

Eine Wetterart manuell auszuwählen übersteuert das Wetter in der gesamten Welt. Die Wetteruhr lässt sich anhalten oder auf 5×, 20× oder 60× beschleunigen. **Automatik · 1×** beendet manuelle Eingriffe und lässt die Wettergebiete ab ihrer aktuellen Position normal weiterziehen. Die Einstellungen bleiben nach einem Neustart erhalten.

### Neu generieren

Beide Schaltflächen unter **Status → Welt & Sicherungen** ersetzen die aktive Welt samt Bauten, Werkbänken, Aufträgen, Inventaren, Ausrüstung, Fertigkeiten, Erkundung und Pflanzenzuständen. Die Verwaltung verlangt den bisherigen Weltnamen zur Bestätigung und sichert den alten Stand. Die Konten bleiben bestehen. **Neu generieren** verwendet denselben Seed und nach Möglichkeit den bisherigen Einstieg. **Mit zufälligem Seed neu generieren** verwendet einen anderen Seed und sucht einen passenden Einstieg. Name, Maßstab und Meeresspiegel bleiben erhalten. Beide Aktionen verwenden den aktuellen Generator.

## Daten und Sicherungen

- Version 0.3.29 verwendet **Kontoformat 3 und Weltformat 7**. Vor dem Wechsel auf Weltformat 7 legt der Server unter `Data/backups/` eine geprüfte SQLite-Kopie mit dem Präfix `pre-v7-` an. Die Migration schützt die bisherige Geländeform im Umkreis von zwei Blöcken um gespeicherte Spielerpositionen und bearbeitete Geländesäulen. Außerhalb dieser Bereiche greift die neue Höhlenerzeugung. Bestehende Welten können dadurch an geschützten Stellen noch alte Höhleneingänge haben.
- Seit 0.2.55 speichert ein eigener Worker bei verbundenen Spielern alle 100 Simulationsschritte (normalerweise fünf Sekunden) den Spielstand. Beim manuellen Speichern und beim regulären Stopp wartet der Server auf den Abschluss des Schreibvorgangs. Die angezeigte Speicherdauer kann daher länger sein als ein einzelner Simulationsschritt.
- `Data/server.sqlite` enthält Konten, persönliche Einstellungen, Sitzungen, Sperren, MOTD, Wettersteuerung, Zeitversatz, aktiven Weltverweis, Betriebszustand und Verwaltungsprotokoll. Zugang, Sitzung und Rücksetzung werden als Prüfwerte abgelegt. Die Migration auf Kontoformat 3 aktiviert Blitze einmal pro bestehendem Profil.
- `Data/worlds/<Welt-ID>/world.sqlite` enthält Generatorparameter, Kalender, Spielerstände, Kartenerkundung, lose Gegenstände und Geländeänderungen. Die Spielerstände umfassen Inventar, Rucksackaufträge, Ausrüstung, Holzfällen und Nahrung. Die Tabelle `workbenches` enthält die Werkbänke einschließlich Aufträgen und Ausgaben. In `forest` liegen die Zustände von Bäumen, Totholz, Beerenpflanzen und Bruchsteinen.
- Mit 0.2.35 wechseln die Konten auf Format 2 und die Welten auf Format 5. Vor der Migration entstehen unter `Data/backups/` geprüfte Kopien mit den Präfixen `pre-v2-` und `pre-v5-`. Die beiden neuen Tabellen `profiles` und `exploration` sind anfangs leer. Die Migration lässt bestehende Figuren, Inventare und Geländeänderungen unverändert. Bei Welten vor Format 4 läuft zuerst die frühere Bereinigung der entfernten Blocktypen. Eine wiederhergestellte Welt bringt ihre Kartendaten aus dem Sicherungszeitpunkt mit. Die Kontoeinstellungen bleiben beim Weltwechsel erhalten.
- Im Panel **Sichern** oder lokal `Source/ops/maintenance.sh backup` verwenden. Der Server legt unabhängige SQLite-Momentaufnahmen und JSON-Manifeste mit SHA-256 unter `Data/backups/` ab. Pro Art bleiben 14 automatische Sicherungen im Abstand von etwa sechs Stunden erhalten. Manuelle Sicherungen und Sicherungen vor Formatwechseln bleiben bestehen. Regelmäßig freien Speicher und die älteren Weltordner prüfen. Für einen Ausfall des Datenträgers eine zusätzliche geschützte Kopie auf einem getrennten Medium vorhalten.
- Ein manueller Weltenwechsel erfordert den bisherigen Weltnamen. Das Panel stoppt die Simulation und sichert die aktive Welt. **Wiederherstellen** prüft die gewählte Sicherung, gibt der Kopie eine neue Welt-ID und schaltet diese aktiv. Konten bleiben erhalten. Bei einer Schreibstörung Spielbetrieb und Speicher prüfen, bevor die Wartung aufgehoben wird.

### Generatoren

Die aktuellen Werte für Generator, Seed, Maßstab und Meereshöhe stehen unter **Status → Welt & Sicherungen**. Neue Welten und deren Vorschau verwenden weiterhin Generator 4 mit unregelmäßigen Flüssen und eigenständigen Seen. Der Eintrag `gen` legt die Generatorversion für alle Chunks fest. Er bleibt bei der Migration auf Weltformat 7 und beim Wiederherstellen erhalten.

Sicherungen aus Generator 1 benötigen die zugehörige ältere Spielversion, etwa 0.2.26, einschließlich ihres Wiederherstellungsprogramms. Die aktuelle Version lehnt solche Welten ab, weil gespeicherte Blockänderungen sonst an falschen Stellen landen würden. Die Generatornummer in einem Spielstand niemals von Hand ändern.

## Wiederherstellung prüfen

Server- und Weltmanifest aus demselben Sicherungslauf wählen und die Dateinamen einschließlich der Endung .json in SERVER_MANIFEST und WELT_MANIFEST eintragen. Das Hilfsprogramm kontrolliert Prüfsummen, SQLite-Integrität, Versionen und die übereinstimmende Welt-ID. Es schreibt ausschließlich in einen neuen Ordner unter `Temp/`, entfernt dort aktive Freigaben, Sitzungen und Einmalcodes und setzt den Startwunsch auf „Stopp“.

~~~bash
node Source/ops/recover.mjs Data/backups/"$SERVER_MANIFEST" Data/backups/"$WELT_MANIFEST"
~~~

Bei vollständigem Datenverlust zunächst alle Spiel- und Verwaltungsdienste einschließlich Socket stoppen. Die aktuelle Datenablage separat erhalten. Die geprüfte Kopie aus dem ausgegebenen Pfad als neues `Data/` bereitstellen. Sie enthält die ausgewählte Welt und die Konten. Sicherungsarchiv und weitere Weltordner gesondert erhalten. Eigentümer `r4craft:r4craft`, Ordnerrechte 0700 und Dateirechte 0600 verwenden. Den Verwaltungsdienst starten und die Welt im Panel kontrolliert freigeben. Änderungen nach dem gewählten Sicherungslauf fehlen in dieser Kopie.

## Aktualisieren und zur vorigen Version zurückkehren

1. Im Verzeichnis `Source/` mit `npm ci`, `npm run check` und `npm test` bauen und prüfen. `npm test` erstellt das vollständige `dist/`. Für die Laufzeit eine neue, leere Version unter `/opt/r4craft/releases/` anlegen. Nur `dist/`, `package.json` und `package-lock.json` dorthin kopieren. Dort `npm ci --omit=dev --ignore-scripts` ausführen. Das Release bleibt im Besitz des Administrators.
2. Im Panel die Wartung ankündigen, sichern und das Spiel stoppen. Den vorherigen Pfad mit `readlink -f /opt/r4craft/current` festhalten. `systemctl stop r4craft-admin.socket r4craft-admin.service r4craft.service` ausführen. Erst nach vollständigem Stopp eine zusätzliche Kopie des ganzen Datenverzeichnisses samt möglichen SQLite-Journalen anlegen.
3. Einen neuen symbolischen Link auf die vorbereitete Version anlegen und ihn mit `mv -T` an die Stelle von `/opt/r4craft/current` setzen. Geänderte Dienstvorlagen einzeln mit den lokalen Einstellungen vergleichen. Bei Bedarf `systemctl daemon-reload` ausführen. Caddy nach Änderungen erst mit `/opt/r4craft/caddy validate --config /etc/r4craft/Caddyfile --adapter caddyfile` prüfen und dann neu starten.
4. `systemctl start r4craft-admin.service` ausführen, anschließend im Panel das Spiel starten. Freien Speicher, Welt-ID, Anmeldung, bisherigen Bau und Wiederbeitritt prüfen. Automatische Migrationen sichern vor dem ersten Formatwechsel den alten Weltstand.
5. Für die Rückkehr wieder Wartung anmelden und alle schreibenden Dienste stoppen. Den neuen Datenstand gesondert aufbewahren. Den Link auf die vorige Version setzen und bei einem Formatwechsel die dazu passende vollständige Datenkopie wiederherstellen. Keine neuere Datenbank mit der älteren Anwendung erzwingen. Anschließend wie in Schritt 4 prüfen.
