# Von R4Craft zu Humanoids

Die Spieladresse wechselt auf [humanoids.r4server.eu](https://humanoids.r4server.eu). Lichttal, Konten, Inventar und der Fortschritt liegen auf demselben Spielserver. Falls du dich erneut anmelden musst, verwende dein bisheriges Konto. Lege kein zweites Konto an.

## Bestehende Desktop-Installation

1. Im bisherigen Launcher **Neuer Launcher** wählen. Alternativ das passende Startpaket direkt auf der neuen Spielseite herunterladen. Zwischenversionen sind nicht erforderlich.
2. Den alten Launcher schließen und das Startpaket in einen eigenen beschreibbaren Ordner entpacken. Unter Windows **Humanoids-Launcher.exe**, unter Linux **./Humanoids-Launcher** starten.
3. **Installieren** lädt das Spiel herunter. Anschließend **Spielen** wählen. Über **Verknüpfung anlegen** kannst du eine Desktop-Verknüpfung erstellen. Den alten Menüeintrag kannst du danach entfernen.

Ab Launcher 1.2.0 befinden sich Spiel und Archiv in den Unterordnern `Game/` und `Releases/` neben der Launcher-Datei. Beim Wechsel von einer älteren Installation wird das Spiel einmal neu heruntergeladen. Die bisherigen Dateien bleiben erhalten. Melde dich mit deinem vorhandenen Konto an. Details stehen in der [Desktop-Anleitung](Desktop.md).

## Betrieb und Rückkehr

Die beiden Domains führen zum gleichen Server. Der Hostname und der Ursprung einer Browseranfrage müssen zusammenpassen. Die alte Adresse bedient weiterhin bestehende Clients. Die Administration bleibt privat.

Launcher bis 1.0.2 erwarten genau festgelegte R4Craft-Adressen. Neben dem Humanoids-Kanal erhalten sie ein eigenes signiertes Manifest mit identischer Versionsnummer, Mindestversion des Launchers, Zeit und denselben Paketprüfsummen. Die vier alten Downloadnamen bezeichnen bytegleiche Archive. Der alte Launcher bietet das neue Startpaket an. Launcher 1.1.0 behält die Versionsgrenze des bisherigen Kanals und prüft das neue Manifest getrennt.

Bei einem fehlgeschlagenen ersten Start kann der Launcher das vorige Spiel mit den bisherigen Dateinamen wieder starten. Bei Betriebsproblemen den neuen Dienst vollständig stoppen, die aktive Installation, Dienstkonfiguration, Datenzuordnung und Webadresse gemeinsam auf den vorherigen Stand zurückstellen und den Spielstand prüfen. Bei unverändertem Datenformat den aktuellen Datenbestand behalten. Eine Sicherung nur bei Bedarf in ein separates Verzeichnis zurückspielen und vor der Aktivierung prüfen. Nie beide Spieleinheiten parallel starten. Bereits verteilte Desktop-Versionen mit einer höheren Korrekturversion aktualisieren.
