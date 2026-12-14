# Lichttal · Weltwechsel von 0.3.29 auf 0.4.44

Am 14. Dezember 2026 ging [0.4.44](https://github.com/R4mboX/r4craft-web/releases/tag/v0.4.44) mit dem Git-Stand `b69bc8f` in Betrieb. Alle drei Clients spielen in der neuen Welt. Der einmalige Import übernahm fünf Konten und zwei Einstellungsprofile. Es gab keine aktiven Sperren. Die bisherigen Sitzungen und der gesamte Spielfortschritt endeten mit dem Wechsel.

Die erste automatische Sicherung von Konten und Welt bestand die Prüfung von Welt-ID, Version, Integrität und Prüfsummen. Der bisherige Datenbestand und die Betriebssicherung blieben getrennt erhalten. Die folgenden Schritte dokumentieren die einmalige Umstellung. Für weitere Updates gilt die [Betriebsanleitung](Betrieb.md#aktualisierungen). Weltanlage und Kontoimport sind abgeschlossen.

## Landschaft

Der Vergleich in Godot umfasste vier natürliche Flussabschnitte. Bei Seed 830 und 13 säumen dichtere Baumgruppen das Ufer. Bei 431 reicht die Baumkrone nah an die Rückseite des Startplatzes. **Seed 1520** lässt den Blick auf die Biegung frei. Die Wiese liegt zwischen Hügel und Fluss, einzelne Bäume stehen am Weg zum Laubwald. Die Hütte aus der Grafikstudie gehört zur Vorschau der Beleuchtung und erscheint in der neuen Welt nicht.

| Parameter | Wert |
| --- | --- |
| Welt und Generator | Lichttal, Generation 1 |
| Seed, Maßstab, Meeresspiegel | 1520, 1, 28 |
| Startblock X und Z | −4 und −135 |
| Position der Figur X, Y, Z | −3,5 · 31 · −134,5 |
| Beeren, Holz und Wasser in X/Z | (−6, −135), (−8, −132), (−15, −135) |

Der Generator prüft eine ebene, freie Fläche von drei mal drei Blöcken und begehbare Wege zu den drei Zielen. Der einmalige Aufruf in der leeren Ablage lautete `r4craft-server world-new Lichttal 1520 1 28 -4 -135`. Die Prüfung erfolgte mit `world-info`. Bis zum ersten Spielstart blieb `calendar_ms` leer. Die Testbeitritte fanden auf einer separaten Kopie statt.

## Vor der Wartung

1. **Veröffentlichung** prüft die [Pakete und Signaturen](Desktop.md#gemeinsamer-veröffentlichungsentwurf) gegen den bestätigten Commit und hält die sechs Dateien im GitHub-Entwurf. Der gemeinsame Stand wird mit isolierten Daten, eigenem Zugang und übernommenen Testkonten auf Web, Linux und Windows unter Wine geprüft. Den vollständigen privaten Linux-Stand neben die bisherige Installation legen. Der Link `/opt/r4craft/current` zeigt weiter auf 0.3.29.
2. **Hostbetrieb** vergleicht die bisherige Installation mit der geschützten Betriebssicherung unter `/var/backups/r4craft/0.3.29-before-0.4/`. Dort liegen der bisherige Link, Programmstand, Node-Laufzeit, Caddy, lokale Konfigurationen, Polkit-Regel, Dienste, Ergänzungen und Startzustände. Mit `sha256sum -c SHA256SUMS` und `tar --compare --numeric-owner --xattrs --acls -f runtime.tar -C /` prüfen. Zugang und Zertifikatsspeicher bleiben getrennt erhalten.
3. **Hostbetrieb** bereitet die acht Einheiten, den Wartungstext, die neue Caddy-Datei und die Polkit-Regel separat vor. Nur Spiel, Steuerung und Sicherungsdienst erhalten `BindPaths=/var/lib/r4craft-v04/data:/var/lib/r4craft`. Für das Spiel die Vorlage von `LoadCredential` zurücksetzen und denselben geschützten Zugangsprüfwert wie bisher einbinden. Adresse und private Schnittstelle des Verwaltungs-Sockets übernehmen. Die alte Datenbindung des Panels darf nicht mitwandern.

## Wartungsfenster

1. **Spielleitung** kündigt den [vollständigen Fortschrittsneustart](Weltneustart.md) vor dem Stopp im Spiel an. **Hostbetrieb** stoppt Verwaltung und Verwaltungs-Socket gemeinsam. Über den bisherigen lokalen Steuerkanal mit `prepare` Beitritte sperren, bei aktiven Spielern die angekündigten zehn Sekunden abwarten, mit `save` speichern und `r4craft.service` beenden. Bei Speicherfehlern abbrechen. Die öffentliche Wartungsseite über Caddy aktivieren.
2. **Hostbetrieb** prüft, dass alle bisherigen Schreiber gestoppt sind, der letzte Stopp erfolgreich war und der Spielport frei ist. Autostart der bisherigen Einheiten entfernen. Den bisherigen Datenbestand als zusammengehörigen Rückkehrstand stehen lassen. Die alte Welt weder öffnen noch löschen. Ausschließlich aus `Data/server.sqlite` per SQLite-Backup eine eigenständige Kontokopie erstellen. Integrität, Schema 3 und SHA-256 kontrollieren. Die Kopie schreibgeschützt neben dem Betriebsarchiv aufbewahren.
3. **Datenübernahme** prüft die neue Ablage auf leere Konten und leeren Fortschritt. Den neuen Server einmalig als Spielkonto mit der neuen Datenbindung und einer nur lesbaren Kontokopie aufrufen. Der Befehl lautet `r4craft-server import-v3 "$kontokopie"`. Konto-ID, Name, Passwortprüfwert, persönliche Einstellungen und zum Import gültige Sperren zeilenweise abgleichen. Als Anlagedatum der neuen Einträge muss der Importzeitpunkt eingetragen sein. Nur Anzahlen ausgeben. Alte Sitzungen, Einmalcodes und Anmeldeversuche bleiben zurück. Spielertabellen, Änderungen, Objekte, Funde und Erkundung bleiben leer. Der Import gehört in keine Starteinheit.
4. **Hostbetrieb** trennt den alten Verwaltungsdienst samt Ergänzung ab, installiert die vorbereiteten Einheiten und die neue Polkit-Regel und setzt den Link auf den neuen Stand. Die alte Spieleinheit bleibt deaktiviert. Dienstverwaltung und Polkit neu laden. Steuerungs- und Verwaltungs-Socket starten und Lichttal über die lokale Steuerung starten. Den Sicherungszeitgeber einschalten. Noch hinter der Wartungsseite Version, Welt-ID, Tick, Speicherbestätigung und privates Panel prüfen.
5. **Veröffentlichung** gibt den geprüften GitHub-Entwurf frei und vergleicht die öffentlichen Downloads mit den signierten Prüfsummen. [Webstand aktivieren](Betrieb.md#linux-betrieb-ab-04), Caddy umstellen und Titel, API, HTTPS, WSS und Portbelegung prüfen. **Hostbetrieb** kontrolliert die erste vollständige Sicherung samt Manifest und hält den alten Stand getrennt vor.

## Rückkehr

Bei Abweichungen die Freigabe anhalten. Falls der neue Stand bereits läuft, den Zugriff über die Wartungsseite schließen. Die neue Welt speichern und sichern. Panel und Verwaltungs-Socket, Sicherungszeitgeber und -dienst, Spiel, Steuerung und Steuerungs-Socket stoppen und die neuen Autostarts entfernen. Den gesamten neuen Stand mitsamt seinen Daten und Journalen getrennt bewahren.

**Hostbetrieb** prüft die Prüfsummen der Betriebssicherung. Die neuen Einheiten und Ergänzungen aus dem Suchpfad nehmen, den bisherigen Link, die alten Einheiten samt Ergänzungen, Polkit und Caddy aus dem gesicherten Stand zurückbringen. Bei unveränderten Laufzeitdateien genügt das Zurücksetzen des Links. Die ursprüngliche Datenbindung kontrollieren. Nach Neuladen von systemd und Polkit die alten Startzustände wiederherstellen und Spiel, Verwaltung und Webdienst starten. Version 0.3.29, Anmeldung und Weltbeitritt kontrollieren. **Veröffentlichung** behandelt einen bereits verteilten Stand nach dem [Rückkehrverfahren für Desktop-Updates](Desktop.md#gemeinsamer-veröffentlichungsentwurf). Zwischen beiden Generationen gibt es keine automatische Zusammenführung.
