# Lokale Verwaltung ab 0.4.33

Der Linux-Dienst `r4craft-control.socket` aktiviert `r4craft-server control` beim ersten HTTP-Aufruf. Ausschließlich das Spielkonto und die Gruppe des Panels dürfen den Socket `/run/r4craft-control.sock` verwenden. Der Verwaltungsdienst besitzt die gleiche Datenberechtigung wie das Spiel und hält eine eigene Sperre für das Auftragsprotokoll. Das Panel erhält nur den Socket. Caddy veröffentlicht keine Verwaltungsroute.

Die Linux-Anbindung unter `Source/rust/src/admin/linux.rs` kennt die Spieleinheit `r4craft-game.service`. Die Regel in `Source/deploy/49-r4craft.rules` gestattet dem Spielkonto nur Start und Stopp dieser Einheit. Ein Neustart besteht aus beiden Schritten. Für die isolierte Probe wählt die lokale Umgebung mit `R4_TEST_INSTANCE` die numerische Instanz einer eigenen Testeinheit. Dienstname, Systembefehl, Dateipfad und SQL lassen sich in keiner Anfrage vorgeben.

## Datenhoheit

Die gestartete Spieleinheit hält die exklusive Sperre der Datenablage. Sie nimmt über `R4_CONTROL` in einem privaten Laufzeitverzeichnis Anfragen der Verwaltung an. Das Spiel übergibt Aktionen an die Spielschleife und bestätigt Speicheraufträge erst nach dem Schreiben. Beim geplanten Stopp werden neue Beitritte gesperrt. Verbundene Spieler erhalten drei Sekunden Vorlauf. Danach sichert die Simulation alle Änderungen und meldet das Ergebnis zurück. Erst dann stoppt systemd den Dienst. Ein expliziter Stopp bleibt über den nächsten Systemstart erhalten. Der Startmodus `--supervised` setzt sowohl den Startwunsch als auch eine aktive Welt voraus.

Nur eine geladene, inaktive oder fehlgeschlagene Einheit kommt für Offlineaufgaben in Betracht. Die Verwaltung prüft den Zustand vor und nach dem exklusiven Öffnen der bestehenden Ablage. Ist der Dienst im Übergang, die Sperre belegt oder ein aktives Spiel nicht erreichbar, scheitert der Auftrag. Die Verwaltung startet in diesem Fall keinen Ersatzschreiber.

## HTTP über den lokalen Socket

| Methode und Pfad | Inhalt |
| --- | --- |
| `GET /v1/status` | Spielzustand, Startwunsch, Welt, Spieler, Sperren, Messwerte und freier Platz |
| `POST /v1/query` | Lesender JSON-Aufruf mit `op` aus `status`, `worlds`, `backups`, `preview`, `chart` |
| `POST /v1/jobs` | JSON mit einer UUID in `id` und dem Befehl in `action` |
| `GET /v1/jobs` | Version der Steuerung und die jüngsten 128 Aufträge, neueste zuerst |
| `GET /v1/jobs/{id}` | Ziel, Zustand, Fortschritt, Zeit und Ergebnis eines Auftrags |

Die Befehle heißen `start`, `stop`, `restart`, `save`, `backup`, `motd`, `message`, `kick`, `recall`, `ban`, `unban`, `offset`, `climate`, `create`, `switch`, `restore` und `delete`. Alle Parameter stehen in `Op` in `Source/rust/src/admin.rs`. Eine Weltersetzung verlangt die aktuelle ID und den exakten bisherigen Namen. Die Wiederherstellung verwendet die UUID eines vorhandenen Sicherungslaufs.

Ein lesender Aufruf auf dem Server geht so.

~~~bash
curl --unix-socket /run/r4craft-control.sock http://localhost/v1/status
~~~

Anfragen sind auf 8 KiB begrenzt. Bis zu acht Abfragen laufen parallel. Die einzige Schreibwarteschlange umfasst einschließlich der laufenden Aktion höchstens zwölf Aufträge. Der Fortschritt bezeichnet Arbeitsschritte. Eine bereits bekannte UUID mit gleichem Inhalt liefert das vorhandene Ergebnis. Abweichender Inhalt ergibt HTTP 409. Bei HTTP 429 ist die Warteschlange voll. HTTP 503 bezeichnet einen nicht verfügbaren Dienst oder eine gesperrte Datenablage, HTTP 504 eine Überschreitung der acht Sekunden für Abfragen.

Die Simulation bekommt drei Sekunden für Kurzbefehle, 30 Sekunden für die Speicherbestätigung und 180 Sekunden für die Sicherung. Ein systemd-Aufruf darf bis zu 90 Sekunden dauern. Bei unklarer Rückmeldung den Zustand und den bisherigen Auftrag prüfen. Unterbrochene Aufträge bleiben nach einem Neustart als Fehler sichtbar. Die Verwaltung führt sie nie automatisch erneut aus. Die atomar ersetzte Datei `control.json` enthält keine Nachrichteninhalte oder Kennwörter. Sie speichert Zeit, Ziel, Aktion, Ergebnis und einen internen Prüfsummenwert für die Wiederholungserkennung. Die Erkennung gilt innerhalb des auf 128 Einträge begrenzten Protokolls.
