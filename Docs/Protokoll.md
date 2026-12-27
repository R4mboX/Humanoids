# Humanoids im Netzwerk

## Gültigkeit

Die drei Godot-Clients und der Rust-Server verwenden in 0.7.82 Protokoll 11 und Katalogschema 1. Die Mindestversion des Clients ist 0.7.82. Das Inventar liefert unter `quests` die erreichten Mengen nach Quest-ID. Die erste noch nicht abgeschlossene Quest im Katalog ist aktiv. Fehlende Einträge zählen als null. Jedes Ziel verweist auf ein Rezept (`recipe`), ein hergestelltes Produkt (`output`) oder eine abgeschlossene Forschungsstufe (`research`). Der Server wertet die erfolgreiche Ausgabe für den Auftraggeber aus. Bereits abgeschlossene Forschungsstufen zählen, sobald das Ziel aktiv wird. Den laufenden Stand liefert die [Kompatibilitätsabfrage](https://humanoids.r4server.eu/api/compatibility). Der Server entscheidet über Regeln, Zeit, Kollision, Gegenstände und Speicherstand.

Der frühere Webclient und sein Node-Server verwendeten Protokoll 6. Für Godot und Rust begann mit 0.4.3 Protokoll 7. Version 0.4.12 führte Protokoll 8 für weltgebundene Geländeteile ein, 0.4.13 Protokoll 9 für die Bewegungsbestätigung und 0.4.17 Protokoll 10 für serverseitige Treffer.

Verbindliche Dateien sind [catalog.json](../Source/contracts/catalog.json) und [protocol.json](../Source/contracts/protocol.json). Godot liest im Editor die Originale und bekommt für jeden Export Kopien. Rust bindet dieselben Dateien beim Kompilieren ein. Der [Verwaltungskatalog](../Source/panel/catalog.py) liest die installierte Fassung. Die TypeScript-Definitionen sind der Vergleichsstand für den bisherigen Dienst.

## Beitritt

Eine Verbindung zu `/play` führt genau einen Spieler in genau eine Welt. Öffentlich läuft sie als WSS über denselben Host wie die HTTPS-API. Der Socket transportiert JSON-Text in UTF-8. Die erste Nachricht ist ein Angebot des Clients. Die Plattform lautet `web`, `linux` oder `windows`.

~~~json
{"t":"join","version":"0.7.82","protocols":[11],"catalog":1,"platform":"web"}
~~~

Der Server prüft vor der Aufnahme die Version als numerisches Tripel ohne Vorzeichen oder führende Nullen. Die Anwendung muss mindestens den Stand `minimum_client` erreichen, die Protokollliste muss die aktuelle Nummer enthalten und das Katalogschema muss übereinstimmen. Eine höhere Spielversion ist bei erfüllten Bedingungen zulässig. Inkompatible Änderungen erhöhen die Protokollnummer. Die Anmeldeprüfung ist davon unabhängig.

`reject` enthält den Grund sowie den benötigten Stand und beendet den Beitritt. Im Browser wird zum Neuladen und auf dem Desktop zum Launcher geführt. Nach `welcome` kennt der Client Welt, Figur, Tick und Einstieg. `ready` bestätigt die geladene Umgebung. Bei Verbindungswechsel verwirft der Client die bisherige Weltansicht, offene Eingaben und ausstehende Nachrichten. Ein alter Job darf nicht in eine neue Verbindung schreiben.

Ab 0.6.31 wartet der Browser mit dem Verbindungsaufbau, bis die ersten Grafikschritte abgeschlossen sind. Nach dem Öffnen des WebSockets hat jeder Client weiterhin 16 Sekunden für die erste Nachricht. Nach einem gültigen `join` des Webclients wartet der Server bis zu 60 Sekunden auf die nächste Spielnachricht. Automatische WebSocket-Pongs setzen diese Frist nicht zurück. Ab `ready` sowie bei Desktop-Clients gilt die reguläre Frist von 30 Sekunden. Bei Überschreitung schließt der Server die Verbindung mit Code 1008 und dem Grund `timeout`.

Während des Ladens wartet der Webclient selbst bis zu 60 Sekunden auf eine Servernachricht. Ab `ready` gelten wieder 20 Sekunden. Der Server bestätigt den Einstieg mit dem ersten Zustand der eigenen Spielfigur.

## Nachrichtengruppen

`t` ist der Nachrichtentyp. In protocol.json bezeichnet jedes Paar `feld:typ` ein erforderliches Feld. Typnamen stehen in `types`, Mengen folgen als Arrays. `object` bezeichnet bei Weltobjekten die Beschreibung aus `types`. Das Feld `state` und die Argumente einer Aktion sind JSON-Objekte, die der fachliche Empfänger auswertet. Nicht bekannte Typen werden nicht als Spielaktionen behandelt. Mit einer neuen Funktion wird der passende Empfänger angeschlossen.

| Richtung | Nachrichten | Bedeutung |
| --- | --- | --- |
| Client → Server | join, ready, view, sync | Kompatibilität, geladene Welt, Sichtweite und neue Grunddaten anfordern |
| Server → Client | welcome, reject | Beitritt mit Welt und Einstieg bestätigen oder mit Begründung ablehnen |
| Client → Server | input | Aufsteigende Sequenznummer und vergangene Dauer des vorherigen Tastenzustands. Achsen −1, 0 oder 1, horizontaler Blickwinkel und Neigung in Radiant. |
| Server → Client | frame, teleport | Bewegungsstände samt Tick und letzter verarbeiteter Eingabe, neue Position bei Versetzung oder Wiedereinstieg |
| Client → Server | action, chat | Einmalige Vorgangskennung je Verbindung. Für action bestimmen kind und args den gewünschten Vorgang. |
| Client → Server | fish | Angel aufladen, auswerfen, einholen, auf einen Biss reagieren oder den Fangbereich steuern |
| Server → Client | catch | Ausgang des Fangspiels, Fischart und Ablage bei vollem Rucksack |
| Client → Server | swing | Kurze Handbewegung ohne Treffer anzeigen |
| Server → Client | result, progress, picked, gained, inventory, station | Ergebnis und Fortschritt einer Aktion, Aufnahme eines Stapels, Plätze und Aufträge |
| Server → Client | hurt, vitals, damage, chat | Handverletzung, Überlebenswerte, erlittener Schaden und Nachrichten |
| Server → Client | chunk, block, objects, object, forget | Grundstand, Blockänderungen, Objektgruppen, Einzelobjekte und Freigabe. Bei Lücke im Revisionsverlauf mit sync neu anfordern. |
| Client → Server | map, ping | Kartenausschnitt anfordern, Laufzeitmessung beginnen |
| Server → Client | map, pong | Kartenkacheln liefern, Laufzeitmessung beantworten |
| Server → Client | weather | Serverzeit und räumliche Wetterwerte zum Interpolieren |

Bei Erfolg enthält `catch.haul` dieselben Animationsdaten wie `player.haul`. Der eigene Client hält sie bis `at + rod_pull_ms` in visueller Serverzeit und unterdrückt währenddessen Linksklicks und Schnellleistenwechsel. Der Fang ist bereits verbucht.

Die lokale Wurfanzeige pendelt zwischen leer und voll. Beim Loslassen übermittelt der Client die dem Füllstand entsprechende Dauer. Beim Auswurf gibt `player.line.thrown` den Abflug des Schwimmers in Serverzeit an. Er liegt in der Mitte der 1.020 ms langen Wurfbewegung. Die Flugbahn endet bei `line.end` zum Zeitpunkt `line.landed`. Nach einem erfolgreichen Fang enthält `player.haul` für eine Sekunde den Startzeitpunkt `at`, die letzte Schwimmerposition `start`, die Fischart `item` und bei vollem Rucksack die Kennung `drop_id` des abgelegten Fisches. Dieses Feld dient nur der Darstellung. Der Server vergibt den Fisch einmal beim Ende des Fangspiels. Nur während `line.fight` ist die Bewegung gesperrt.

Nur der noch ungesendete vollständige `frame` darf durch einen neueren ersetzt werden. Die größte bestätigte Eingabesequenz bleibt erhalten. Alle übrigen Nachrichten werden geordnet übertragen. Bei erneuter Vorgangskennung wird dasselbe Ergebnis zurückgegeben, ohne die Wirkung zu wiederholen. Bislang gibt es nur WebSocket. Eine mögliche spätere UDP-Übertragung kann veraltete Bewegungsstände anhand von Tick und Sequenz erkennen. Inventar und Aktionen behalten den geordneten Kanal.

## Zahlen, Einheiten und Gelände

- JSON-Ganzzahlen werden ohne Nachkommastellen gesendet. u8, u16 und u32 sind vorzeichenlos mit 8, 16 und 32 Bit. i8 und i32 sind vorzeichenbehaftet. u53 liegt zwischen 0 und 9 007 199 254 740 991. Größere und dauerhafte Kennungen sind Strings bis 64 Byte. f64 muss endlich sein. Vor einer Ganzzahlkonvertierung Bereich und Ganzzahligkeit prüfen.
- Zeitstempel sind Unix-Millisekunden, Dauern in Millisekunden. Spielphysik rechnet in Sekunden und Blöcken. Ein Schritt entspricht 50 ms, ein regulärer Bewegungsstand 100 ms. Die Spieluhr verwendet Europe/Berlin. Ein Eingabepaket enthält höchstens 200 ms, das Fenster umfasst 64 Eingaben.
- JSON-Nachrichten umfassen höchstens 8 KiB vom Client und 256 KiB vom Server, jeweils vor Kompression. Größere Kartenausschnitte auf mehrere Antworten aufteilen. Chattexte haben höchstens 240 Zeichen. Positionen liegen horizontal im Bereich ±10 Millionen Blöcke.
- Y zeigt nach oben, bei Winkel null blickt die Kamera nach −Z. Ein Block beginnt am ganzzahligen Minimum. Koordinaten und Chunkzuordnung immer abrunden, auch bei negativen Werten. Die Spielerposition ist der Fußpunkt. Die Werkbankrichtungen folgen den vier X/Z-Vektoren im Katalog. Baum- und Objektformen geben Radius und Höhe in Blöcken an.
- Ein Chunk enthält 16 × 16 × 96 Werte, Index `x + 16*z + 256*y` mit lokalen X/Z-Koordinaten. Lauflängen bestehen abwechselnd aus Block-ID und positiver Anzahl. Genau 24 576 Blöcke ergeben einen vollständigen Abschnitt. ID 0 bezeichnet Luft. Der Speicherplatzhalter 65535, reservierte IDs und Inventargegenstände sind keine gültigen Blockwerte.
- Rezepte mit Dauer null sind am betreffenden Ort nicht verfügbar. Inventarplatz 0 ist die erste Schnellwahl. Die Auswahl 9 entspricht auf der Tastatur der 0 für freie Hände. Sie ist kein zusätzlicher Lagerplatz.

## Erste gemeinsame Partie

`welcome.initial_chunks` gibt die Zahl der erwarteten Grundstände an. Erst wenn die Geometrie dieser Chunks bereit ist, sendet der Client `ready`. Die Gruppen `chunk` und `objects` beziehen sich auf dieselbe Koordinate und Revision. Der Client fragt eine ausgelassene Revision über `sync` neu an. Geordnete Aktionen quittiert der Server mit `result`. Sichtbare Blockänderungen stammen aus `block` oder dem Grundstand. Der Referenzserver merkt sich die letzten 64 Antworten je Verbindung. Während des Ladens und im Leerlauf hält `ping` die Verbindung aktiv.

Der lokale Testzugang ist nur im Entwicklungsbuild mit `reference` enthalten. Das Browser-Testkonto erhält über `POST /api/reference` ein auf `/play` beschränktes Cookie. Der native Client gibt seine lokale Sitzung beim WebSocket-Handshake an. Nach dem Wiederverbinden werden die komplette Umgebung und die eigene bestätigte Position vom Server geladen.

## Kontozugang

Seit 0.7.49 wählen Browser und Desktop zuerst den Server. Erst „Spiel starten“ ruft dort `status` auf. Die Clients senden ihre Kontoanfragen über HTTPS mit `POST /api/<Aktion>` und den JSON-Feldern `protocol` und `version`. Für ältere Clients enthält die Antwort auf `status` weiterhin `access: true`. Bei gültiger Sitzung liefert der Server zusätzlich das Profil mit Einstellungen und Tagesmeldung.

`login` und `register` verwenden die Felder `name` und `password`. `reset` erwartet zusätzlich `code`. Bei aktiver Sitzung ändert `password` das eigene Passwort mit `old` und `password`. `logout` meldet ab. `delete` verlangt eine gültige Sitzung, den zugehörigen `name`, das aktuelle `password` und `confirm_delete: true`. Bei Erfolg liefert der Server `deleted: true` und widerruft die Sitzung. Fehler enthalten `error` und gegebenenfalls eine Wartezeit in `wait`.

Beim Wechsel lädt der Browser den Webclient des Zielservers über `/?spielen#beitreten`. API und Spielverbindung bleiben auf dessen Ursprung. Der Server prüft Host und Origin und setzt das Sitzungscookie `__Host-sid` mit Secure, HttpOnly und SameSite Strict. Bei abweichendem HTTPS-Port lautet der Name `__Host-sid-<Port>`. Desktopprogramme senden bei Kontoaufrufen `X-R4-Client: desktop`. Sie erhalten nach der Anmeldung den Sitzungsschlüssel in `session` und verwenden ihn bei weiteren Kontoaufrufen und beim WSS-Verbindungsaufbau als Bearer im Authorization-Header. Der Browser verwendet dafür sein Sitzungscookie. Eine erneute Anmeldung widerruft die bisherige Sitzung des Kontos auf allen Plattformen. Geheimnisse gehören weder in URLs noch in Spielnachrichten oder Protokolldateien.

## Laufendes Gelände ab 0.4.12

Der Einstieg umfasst die neun Chunks um den Fußpunkt. Die vollständige Umgebung dieses 3 × 3-Felds muss gezeichnet sein, bevor Godot `ready` sendet. Danach gilt die gewählte Sichtweite. Die Sortierung bevorzugt geringe quadratische Entfernung und bei gleichem Abstand die Blickrichtung. Pro Spieler stehen höchstens vier Geländepakete zur Übertragung bereit. Rust wertet den Rückstau je Verbindung aus und verschiebt weitere Grundstände. Die Statuswerte `terrain_queue_max` und `terrain_deferred` zeigen die höchste Belegung und die Gesamtzahl der Verschiebungen an.

Jede Nachricht für `chunk`, `objects`, `block`, `forget` und `sync` enthält `world`. Zu einem Grundstand gehören zuerst die nummerierten Blockteile, dann die Objektteile. `part` beginnt jeweils bei 0 und `parts` zählt die Teile des jeweiligen Typs. Pro Teil werden höchstens 2.048 Lauflängenpaare versandt. Auch ein leerer Objektsatz hat einen Teil. Erst mit dem letzten Objektteil werden Daten und Revision gemeinsam sichtbar. Bei Lücken fordert der Client den vollständigen Stand an. Die geordnete Geländeübertragung läuft separat von Aktionsergebnissen und der jeweils neuesten Bewegungsbestätigung, die zwischen zwei Teilen Vorrang haben.

Ein Dienst je aktiver Welt lädt höchstens 24 ausstehende Aufträge. Die Simulation behält bis zu 1.600 Abschnitte mit je 48 KiB Blockdaten zuzüglich Objekten, Verwaltungsdaten und Übertragungspuffern. Der verfügbare Platz wird bei vielen Spielern aufgeteilt. Die letzten drei Sekunden bleiben bei ausreichendem Platz zum Zurücklaufen im Cache. Ein Wechsel der Welt trennt die Warteschlangen. Ein erneuter Beitritt startet mit leerem Clientbestand.

## Bewegungszeit und Vorhersage

`input` beschreibt mit `span_ms` in Millisekunden die Dauer des vorherigen Tastenzustands. Der erste Wert beträgt null. Die Achsen beziehen sich auf die Figur. X ist nach rechts positiv, Z beim Vorwärtsgehen negativ. Drehungen werden im Bogenmaß gesendet. Die Neigung beeinflusst allein die Blickrichtung. Rust rechnet mit f64, GDScript mit einzelnen 64-Bit-Werten in Arrays. Die Umwandlung in Vector3 erfolgt für die Darstellung.

Der Server bestätigt nur vollständig verarbeitete Zeitabschnitte. Pro Eingabe akzeptiert er 0 bis 200 ms und teilt die Dauer in höchstens 50 ms lange Schritte. Das Zeitguthaben wächst um die verstrichene Simulationszeit. Bei mehr als 600 ms oder 64 offenen Zeitabschnitten wird der überalterte Stapel verworfen. `frame.seq` bezeichnet die letzte abgeschlossene Eingabe, `discarded` die letzte verworfene. Ohne weitere Bewegungseingaben wirkt nach Ablauf der Reserve weiterhin die Schwerkraft.

Godot sendet bei Tastenwechsel und sonst ungefähr alle 50 ms. Auf Bestätigungen im Abstand von 100 ms spielt es die offenen Abschnitte erneut ab. Bleiben Fortschritte aus, endet die Vorhersage nach 700 ms. Kleine horizontale Korrekturen bis 0,32 Blöcke werden nur an der Kamera abgebaut. Die Prüfung umfasst die halbe und ganze Verschiebung. Beim Loslassen, in der Luft oder nach einer verworfenen Sequenz entfällt der Ausgleich. Fokusverlust und lange Pausen lösen einen Neustart der Eingabefolge über `reset` aus. Ein `teleport` derselben Welt setzt Position, Blick und Vorhersage auf den bestätigten Stand.

### Wetter und Spieluhr

`weather` trägt die Welt-ID, `reset` und `region`. Der Server aktualisiert alle drei Sekunden sowie beim Wechsel der Rastermitte. Zwei 3×3-Felder im Abstand von sechs Sekunden liefern je Messpunkt elf Werte. Das Raster beginnt bei `left,top` und hat 64 Blöcke Abstand. Godot interpoliert zwischen den vier Nachbarn und den beiden Zeitpunkten. Acht Fernwerte stehen in `horizon`. Die Uhr folgt `clock` mit der seit dem Empfang monoton verstrichenen Zeit. Bei einem Sprung, neuen Wettervorgaben oder Tageswechsel ersetzt ein Reset die bisherige Interpolation.

### Inventar und Gegenstände

Seit 0.5.1 zeigen Schnellleiste, Hand und Inventar die lokal gewählte Position sofort an. Pro Figur ist höchstens eine Inventaranfrage unterwegs. Bei weiteren Eingaben zählt das Mausrad ab der sichtbaren Auswahl weiter. Nach der Antwort sendet der Client nur den zuletzt gewünschten Platz mit der aktuellen Revision. Eine abgelehnte Auswahl fällt auf den bestätigten Stand zurück, sofern keine neuere Eingabe vorliegt. Für die Bewegung bleibt der bestätigte Platz maßgeblich. Bis zur Bestätigung sind Aktionen mit dem Gegenstand gesperrt.

`inventory` enthält den vollständigen Stand des eigenen Rucksacks. `selected` von 0 bis 8 bezeichnet einen der ersten neun Plätze. Der Wert 9 steht für freie Hände und ist als Auswahl unabhängig vom zehnten Lagerplatz. Die Aktionen `select`, `move`, `shift`, `drop` und `pickup` führen die zuletzt empfangene Revision mit. Änderungen an mehreren Plätzen und an Weltstapeln werden in einer Transaktion gespeichert. Erst danach erhält der Absender das neue Inventar und die Bestätigung. Der Server merkt sich die letzten 64 Antworten je Figur. Auch nach Ablauf dieses Fensters verhindert die Revisionsprüfung das erneute Ausführen einer älteren Inventaränderung.

`frame.drops` zeigt bis zu 128 nahe Gegenstände in bekannten Chunks. Landung, 350 ms Wartezeit, Sicht und Reichweite prüft die Simulation. Gleichartige Funde aus dem Blockabbau werden nach der Wartezeit bei freier Sicht bis zwei Blöcke Abstand bis zur Stapelgrenze zusammengefasst. Ein Stapel verschwindet zehn Minuten nach dem jüngsten darin enthaltenen Fund. Bei Teilaufnahme behält die Restmenge ihr Ablaufdatum und bekommt eine neue Kennung, damit die Fluganimation des aufgenommenen Teils sie nicht verdeckt. Das Ablaufdatum gilt auch bei gestopptem Server.

### Bauen und Abbauen

`build` und `mine` geben die getroffene Zelle, die erwartete Blockart und die Inventarrevision an. Der Server folgt dem Blickstrahl ab dem Auge bis maximal 5,8 Blöcke und bestimmt den Bauplatz aus der zuletzt durchquerten Zelle. Beim Bauen muss die Inventarrevision übereinstimmen. Für `mine` prüft der Server den gewählten Platz `slot` und den Gegenstand `item` (0 für die leere Hand). Automatisch aufgenommene Gegenstände oder neue Erfahrungspunkte unterbrechen den Abbau bei unveränderter Hand nicht. Die Vierteldrehung `turn` folgt dem Blickwinkel. Bei jedem Kontakt meldet der Client `contact` mit der Auftragskennung und der laufenden Schlagnummer. Der Server prüft Schlagrhythmus, Blickstrahl, Reichweite, Hand und Ziel. Bei derselben Blockzelle und Blockart darf die getroffene Fläche wechseln. `progress` meldet bestätigte und benötigte Treffer in `hits` und `required`. Die Risse folgen diesen Werten. `cancel` benennt den ursprünglichen Vorgang. Wegsehen, fehlende Eingaben oder Änderungen an der ausgewählten Hand stoppen den Abbau. Weicht beim Start des Blockabbaus der Blickstrahl ab, antwortet der Server wie bei einem Zielwechsel während des Abbaus mit `ok=false` und leerem `reason`. Bei gehaltener Maustaste prüft der Client das aktuelle Ziel erneut. Treffer sind an den jeweiligen Auftrag gebunden. Erst `result` bestätigt den Ausgang. Bei einer Handverletzung meldet `hurt` die verbleibende Sperrzeit in Millisekunden. Die Spielwelt sendet Änderungen in Revisionsreihenfolge und ersetzt fehlende Zwischenstände durch vollständige Chunks.

### Objekte im Gelände

Der Chunk am Wurzelpunkt besitzt das ganze Objekt einschließlich aller überstehenden Teile. Nach dem Grundstand meldet `object` eine einzelne neue Revision mit Kennung und Ersatzwert oder `null` für die Entfernung. Die Revisionsfolge ist mit Blockänderungen geteilt. Gespeicherte Löschungen unterdrücken auch beim nächsten Generieren das ursprüngliche Objekt.

Beim Fällen enthält die Baumänderung die bisherige Ausrichtung in `standingAngle`, die Fallrichtung in `angle`, die Hangsteigung in `slope` und die Serverzeit in Millisekunden in `fallen`. Der Stamm setzt nach etwa 1,45 Sekunden auf. Nach 1,55 Sekunden gibt der Server die fünf Abschnitte zum Zerlegen frei.

Bei einem Objekttreffer enthält `mine` die Ursprungskachel in `cell`, Block 0, die Kennung `target` und die Nummer `part`. −1 bezeichnet den stehenden Baum, −2 Totholz, −3 den Stumpf, −4 eine Beerenpflanze, Flachs oder Einkorn und −6 eine Fackel. Die frühere Nummer −5 entfällt. Liegende Stämme tragen die Abschnittsnummern 0 bis 4. Totholz und Fackeln werden ausschließlich über `collect` mit `target` und `rev` aufgenommen. Der Server prüft den nächsten sichtbaren Treffer in Reichweite und entfernt das Objekt nur, wenn der gesamte Ertrag ins Inventar passt. Reisighaufen liefern 1–2, Moosstämme 3–5 und Astgabeln 2–3 Holz. Eine aufgehobene Fackel bleibt als Gegenstand erhalten. Die Hand darf belegt sein.

Die Art 8 steht für eine Fackel. Die Normale und die Stützzelle bestimmen ihre Ausrichtung. Wie Totholz lässt sie sich über `collect` einsammeln.

### Werkbänke und Aufträge

### Gemeinsames Stationsfenster ab 0.7.40

Alle Stationen sind Objekte der Art 7. Beide Tischhälften teilen eine Kennung. `use` öffnet die anvisierte Station, ein leeres Ziel beendet die Ansicht. Bei Zugriffsverlust sendet der Server `closed`. Die Antwort `station` enthält `icon`, die örtlichen `recipes`, `input` (16), `output` (5), `jobs` (bis 5) und `fuel` (2, nur bei Feuer oder Ofen nutzbar). Der Client filtert anhand der weltbezogenen Fertigkeiten. Ein leerer Stationsname und Revision 0 bezeichnen die persönliche Herstellung.

Seit 0.7.46 nennt der Objektzustand über `icon` die Gegenstands-ID der Station. Der Schreinertisch verwendet 129, der Mahlstein 130. Beim Mahlstein steuert `mill_until` die Drehung des Läufers. Bei älteren Objekten ohne `icon` erkennt der Client die Station weiterhin an `mason`, `kiln_until` und `fire_until`. Bei Tischrezepten mit positiver `bench_ms` bezeichnet `station` den benötigten Tisch. Fehlt das Feld, gilt die Werkbank.

Alle Änderungen prüfen Spielerrevision `rev`, bei Stationszugriff auch Reichweite und `bench_rev`. `transfer` verschiebt ab Quellfach `slot` in die Eingabe oder zurück (`put`), bei `fuel` in die Brennstofffächer oder zurück. `withdraw` entnimmt aus der Ausgabe. Bei beiden Aktionen bedeutet `single` ein Stück. Für gezieltes Verschieben sendet der Client `station_move` mit `from`, `slot`, `to` und `target_slot`. Der Server prüft beide Fächer vor dem Verschieben, Stapeln oder Tauschen.

`craft` prüft Rezept, Ort, Stufen und `count` (positive Anzahl Durchgänge, Standard 1). Die Buchung erfolgt atomar. Die Station ergänzt freie Eingabebestände erst aus der Ausgabe und dann aus dem Spielerinventar. Die Warteschlange reserviert die Mengen in Reihenfolge. Eine Entnahme kürzt nur ungedeckte Durchgänge. Stapelbare Ergebnisse teilen je Besitzer und Rezept einen Platz. `paid` zählt bereits bezahlte Durchgänge, bei neuen Stationsaufträgen höchstens einen. Persönliche Aufträge werden beim Einreihen bezahlt. `cancel_job` nennt die Auftrags-ID in `target` und bricht einen Durchgang oder bei `all` den Rest ab. Der laufende Durchgang hat Rückgabeplatz. Bei übergroßen Altaufträgen oder persönlichen Aufträgen kann Überlauf in den Rucksack oder als Gegenstand in die Welt gehen.

`end_ms` ist der nächste Abschluss in Serverzeit, bei Pause gilt `left`. Fertige, blockierte Ergebnisse bleiben erhalten. Ältere bezahlte Stapel, Ofenprodukte und Mahlzeiten behalten ihre Laufzeiten. Frühere Ausgaben ab Fach sechs kommen in die erweiterte Eingabe. Besitzerlose Altaufträge von Feuer und Ofen sind gemeinsam bedienbar.

### Fertigkeiten und Ausrüstung

`inventory` enthält `xp` für Holzfällen, `mining_xp` für Bergbau, die vier `gear`-Plätze in Katalogreihenfolge und die vom Server berechnete Summe `armor`. Die Aktion `equip` benötigt den Ausrüstungsplatz `slot`, den Inventarplatz `place` und `remove` für die Richtung. `equip_all` verwendet nur die Richtung und die übliche Inventarrevision. Andere Spieler erhalten die sichtbaren Teile über `gear` im Bewegungsbild.

### Ernte und Essen

`welcome` und `frame` enthalten die reale Serverzeit `now` in Millisekunden. Bei Beerenpflanzen, Flachs und Einkorn geben `state.planted` und `state.ripeAt` die Zeitpunkte für Aussaat und Reife an. Eine fehlende Reifezeit bedeutet erntereif. `harvest` übergibt Ziel und Inventarrevision. Die vollständige Ernte muss in den Rucksack passen. Das schließt einen eventuell ausgewürfelten Flachssamen ein. Bei Platzmangel bleiben Inventar und Pflanze unverändert.

Nach erfolgreicher Ernte verschiebt der Server bei Brombeeren und Walderdbeeren `state.ripeAt` um eine Stunde ab dem Erntezeitpunkt. Bei wildem und selbst gesätem Flachs (Art 9) und Einkorn (Art 10) sendet er stattdessen die Entfernung über `object`. Erst eine neue Aussaat legt ein neues Objekt an.

Seit 0.5.43 löst ein einzelner Klick mit ausgewählter Nahrung genau eine Aktion `eat` aus. Platz, Gegenstand und Inventarrevision müssen stimmen. Der Server sendet die Dauer von 500 ms in `progress`. Der Client zeigt beim Essen keinen Fortschrittsbalken. Nach dem bestätigten `result` ist für den nächsten Bissen ein neuer Klick nötig. Der Server meldet `vitals` bei Änderungen an Leben, Atem, Nahrung oder Todesort. `body.starving` bestimmt den Tempofaktor der Simulation und der Vorhersage.

### Tod und Neustart

`vitals.protection` enthält die verbleibende Zeit in Millisekunden. `damage` nennt Ursache und Schaden. Das Feld `dead` im Bewegungsbild blendet verstorbene Figuren für andere aus. Während des Todes wartet der Server auf `respawn`. Bei lebenden Figuren benötigt `reset` die aktuelle Inventarrevision und eine ausdrückliche Bestätigung.

Beim ersten Beitritt in einer Welt sucht der Server vor `welcome` einen Landeplatz. `ships` enthält die Schiffe der Umgebung nach Konto-ID. In `welcome` und `teleport` gibt `home` die Position des eigenen Kryopods für den Kompass an, auch außerhalb der Sichtweite. Ohne Schiff ist der Wert null. Das Feld `pod` in `welcome` und `teleport` bezeichnet den eigenen geschlossenen Kryopod. Bis zum Ausstieg unterbindet der Server Bewegung und Weltaktionen. `open_pod` hat keine Argumente. Der Server prüft Eigentümer und Position, sucht einen freien Ausstieg und speichert Türzustand und Spielerposition gemeinsam. Bei belegtem Ausstieg kann der Client die Aktion mit einer neuen ID wiederholen.

Bei `respawn` und beim bestätigten `reset` lädt der Server die Umgebung des eigenen Schiffs und platziert die Figur erneut im geschlossenen Kryopod. Bestandsfiguren ohne Schiff erhalten dabei ihren Landeplatz. Vor einem Reset prüft der Server die Inventarrevision auch während der Landeplatzsuche. Erst wenn der Kryopod frei ist, setzt er die Figur und ihre Karte zurück. Bei einem Fehler bleiben Figur und Karte erhalten. Ein normaler Verbindungsaufbau erhält die letzte sichere Position. Bei einem ausstehenden Ausstieg richtet der Server die Figur vor `welcome` an der aktuellen Mitte des geschlossenen Kryopods aus. Der Landeplatz bleibt dabei unverändert.

Erst nach Speicherung meldet der Server den neuen Zustand mit `teleport`. Bewegungsfolgen bis einschließlich `seq` sind erledigt. Die Darstellung verwirft die bisherige Vorhersage und ältere Bewegungsbilder. Nur bei `reset=true` wird die Erkundung verworfen.

### Persönliche Karte

Eine Kachel deckt 32 × 32 Spalten ab. Negative Weltkoordinaten werden abgerundet. `map` nennt die Welt, den Zähler `epoch` der Figur in dieser Verbindung, die linke obere Kachel, Breite und Höhe bis je 16 Kacheln sowie bereits lokal vorhandene Kachelkoordinaten. Ein leeres Fenster beendet die Übertragung. Beim Charakter-Reset erhöht sich der Zähler in `teleport`. Alte Antworten werden verworfen. Ein neuer Beitritt startet mit leerem Cache.

Je Antwort kommen höchstens vier sichtbare Kacheln hinter den Bewegungsbildern und dem Gelände. `mask` enthält 128 Byte, je ein Bit pro Spalte mit X als schnellster Achse und dem niedrigsten Bit zuerst. Nur für gesetzte Bits folgen in `terrain` jeweils fünf Byte für Rot, Grün, Blau, Höhe und Biomindex. Beide Felder verwenden Base64. Der Server kombiniert gespeicherte Entdeckungen mit noch ausstehenden Änderungen. Die Datenbank speichert nur die Maske.

### Figuren und Chat

Jedes Bewegungsbild enthält die eigene Figur und lebende Mitspieler unter 65 Blöcken Entfernung in geladenen, angeforderten Chunks. `incarnation` wechselt beim Wiedereinstieg. Ein solcher Wechsel oder ein großer Positionssprung beendet die Interpolation. `work` und `started` steuern die Armbewegung, `swim`, `run` und `slow` die Haltung. Nur bei offener Karte enthält `markers` zusätzlich die weltweiten Positionen und Blickrichtungen.

Die Eingabe `chat` sendet eine Nachrichtenkennung und Text. Der Server verwendet den Kontonamen und setzt das Kennzeichen `system` ausschließlich für eigene Meldungen. Die Grenze von 240 UTF-16-Einheiten entspricht dem bisherigen Webclient. Der Server bereinigt Steuerzeichen und Leerraum. Die Clients geben Text ohne Auswertung von Formatbefehlen aus.

### Handbewegung und Verletzung

`swing` zeigt den nahen Mitspielern auch kurze Gesten ohne Treffer. Die Geste selbst ändert keine Blöcke. Der Server meldet `hurt` mit der Restzeit in Millisekunden. Nur beim ersten Treffer setzt er `fresh` für den einmaligen Warnlaut und die Partikel. Beim erneuten Beitritt gilt die verbleibende Zeit. Nach fünf Sekunden gibt der Server die Hand mit `remaining = 0` wieder frei.

### Kontoeinstellungen

`POST /api/settings` benötigt die bestehende Anmeldung, `protocol` und das vollständige Objekt `settings`. Die Namen, Grenzen und Voreinstellungen stehen in `Source/contracts/preferences.json`. Tasten verwenden physische DOM-Codes, beispielsweise `KeyW` oder `ControlLeft`. Der Server lehnt doppelte oder reservierte Belegungen, zusätzliche Felder und Werte außerhalb der Grenzen ab. Das gespeicherte Konto bleibt bei einer Ablehnung unverändert. `status` und die Anmeldung liefern die Einstellungen wieder aus.

Die tatsächlich nutzbare Sichtweite wird zusätzlich im Client begrenzt und mit `view` übermittelt. Diese lokale Begrenzung verändert den gespeicherten Wunschwert nicht. Angaben zum Desktopfenster bleiben lokal.

Die Begrüßung enthält zusätzlich `sea` als ganzzahlige Meereshöhe des Generators. Der Client verwendet sie als Bezug für den Bodennebel. Die tatsächliche Wasseroberfläche ergibt sich weiterhin aus dem lokalen Blockbestand.

### Strömung und Niederschlag

Nur Teil null eines `chunk` darf `current` enthalten. Neun Paare aus vorzeichenbehafteten ganzen Zahlen geben die X- und Z-Komponente in Hundertsteln an. Die Punkte liegen zeilenweise bei 0, 8 und 16 Blöcken relativ zum Chunkanfang. X läuft zuerst. Ohne das Feld gilt überall null. Das Feld steuert ausschließlich die Darstellung. Die serverseitige Ausbreitung von Wasser bleibt getrennt.

`weather.region.paused` hält die Wolken- und Niederschlagsbewegung an und verhindert neue Gewitterereignisse. `horizon` enthält acht Proben aus Regenmenge und Ladung in 415 Blöcken Entfernung. Die erste liegt in Richtung +X, die dritte in Richtung +Z.

`gained` liefert Gegenstands-ID `item` und Menge `count` für die persönliche Anzeige nach Aufnahme, Ernte oder Fertigstellung eines Auftrags. Die Nachricht verändert das Inventar nicht.

`picked` meldet die Stapelkennung `id`, die sammelnde Figur `player` und die letzte Position `p` an den Empfänger und bei freier Sendekapazität an nahe Beobachter. Der kurze Flug betrifft nur sichtbare lose Stapel. Eine manuelle oder automatische Aufnahme erzeugt das Geräusch erst nach dem Speichern. Ein konkurrierender fehlgeschlagener Versuch oder das bloße Umordnen des Inventars bleibt stumm.

## Kompatibilitätsabfrage

`GET /api/compatibility` meldet ohne Anmeldung ausschließlich `version`, `minimum`, `protocol` und `catalog` als JSON. Der Launcher merkt sich die letzte erreichbare Antwort. Seit 0.4.41 sendet der Client bei den Kontoanfragen auch `version`. Die Antwort 409 fordert bei einem veralteten Stand zum Neuladen im Browser bzw. zum Öffnen des Launchers auf. Frühere Clients ohne Versionsfeld werden weiterhin beim Beitritt vollständig geprüft. Eine höhere Wartungsnummer allein erzwingt kein Update. Beim Spielbeitritt sind das gemeinsame Protokoll, die passende Katalogfassung und die numerische Mindestversion ausschlaggebend.

## Feuer und Ofen

`ignite` und `extinguish` steuern das Lagerfeuer. `fire.due` ist der nächste Kohlezeitpunkt, `fire.left` die Restzeit bei Pause. Pro Holz entstehen nach 180 Sekunden eine Kohle und unabhängig davon je zehn Sekunden ein bestellter gebratener Fisch. Der Ofen nimmt Holz oder Kohle (180 bzw. 360 Sekunden) und bezahlt bei Start 30 Sekunden aus dem Guthaben. `kiln.left` ist die Restglut danach. Beide Stationen nehmen nur explizite Aufträge an. Die Feuerdarstellung folgt `fire_until` bzw. `kiln_until`.

## Bordlabor

Der Client sendet beim Erforschen die Aktion `research` mit Knoten-ID `id` und Inventarstand `rev`. Der Server prüft den Blick auf die Bildschirmfront, den Charakterzustand, die Voraussetzungen und die Kosten. Im Inventar steht unter `research` entweder `null` oder das laufende Projekt mit `id` und dem absoluten Endzeitpunkt `end_ms` in Millisekunden. Der Server zieht die Kosten beim Start ab und speichert das Projekt. Erst nach Ablauf ergänzt er die Liste `researched` und sendet die neue Inventarrevision. Für die Anzeige der Restzeit dient `now` als Zeitreferenz. Ein weiterer Auftrag für dieselbe ID verbraucht kein Material.

Im gemeinsamen Katalog steht unter `research` je Projekt eine stabile `id`, die `category`, die Item-ID `icon`, die Position `row` ab 0 und `column` von 0 bis 2, die Liste `requires` der Vorgänger, bis zu vier Materialpaare `cost` aus Item-ID und Anzahl und die Liste `recipes` der Rezeptcodes. Die Vorgänger liegen in früheren Zeilen derselben Kategorie. Nur zugeordnete Rezepte wechseln von Fertigkeitsstufen zur Forschung. Die Stufe `level` benötigt `duration_ms` Millisekunden. Der höchste erforschte Wert `fishing_height` bestimmt die Höhe im nächsten Fangspiel. Gleichnamige Stufen teilen sich über `key` die Sprachkennung anstelle der ID. Die Texte heißen `research.category.<Kategorie>`, `research.node.<ID>.title` und `research.node.<ID>.description`.

## Übersetzbare Meldungen ab 0.7.63

Protokoll 11 bleibt gültig. HTTP-Fehler, `reject`, `result`, `damage`, `vitals` und Systemchat dürfen zusätzlich `message_id` und ein Objekt `params` enthalten. Die vollständige Liste der IDs steht unter `server.*` im [Sprachkatalog](../Source/locales/de.po). Die bisherigen HTTP-Statuscodes und `reject.code` bleiben für die Ablaufsteuerung maßgeblich. Eine leere ID steht für eine leere Meldung oder einen alten Text.

| Ereignis | Kennungen und Parameter |
| --- | --- |
| Konto | z. B. `server.credentials`, `server.name_taken`, `server.rate_limit`. `wait_ms` enthält Millisekunden. |
| Beitritt | z. B. `server.update_web`, `server.update_launcher`, `server.maintenance`, `server.kick`. |
| Aktionen | z. B. `server.pod`, `server.ingredients`, `server.inventory_full`. `uid` und `ok` bestimmen das Ergebnis. Gegenstände und Mengen bleiben Zahlen in `inventory`, `station` und `catch`. |
| Schaden und Tod | `server.fall` oder `server.drown` mit `amount`. Bei Tod sendet `server.death` die Felder `cause_id`, `x`, `y`, `z`. |
| Chat | `server.joined` und `server.left` mit `name`, außerdem `server.chat_wait`. `sender_id` übersetzt die Absender Welt, Server und Spielleitung. Text von Spielern und Mitteilungen der Spielleitung bleiben im Original. |

Für bisherige Clients bleiben `error`, `wait`, `reason`, `cause`, `death`, `from` und `text` verfügbar. Der Client zeigt bei fehlender Kennung den alten Text und bei unbekannter Kennung eine lokale Ersatzmeldung. Bei neuen Spielständen werden Todesursache und Koordinaten getrennt gespeichert. Bestehende Todesmeldungen sind bis zum Wiedereinstieg weiterhin lesbar.
