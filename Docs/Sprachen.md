# Sprachen in Humanoids

Deutsch ist die Rückfallsprache. Unter **Einstellungen → Allgemein → Sprache** wählst du die Systemsprache oder eine feste Sprache. Die Vorschau wechselt sofort. Speichern behält die Auswahl lokal für alle Server und Konten. Im Browser liegt sie in `user://language.txt`, auf dem Desktop unter `Humanoids/language.txt` im Konfigurationsordner des Benutzers. Die Datei enthält `auto` oder ein Sprachkürzel. Bei regionalen Varianten wird zuerst die genaue Variante, dann die Grundsprache und zuletzt Deutsch verwendet.

## Texte pflegen

1. Eine dauerhafte, sprachunabhängige Kennung wie `quest.workbench.title` in [de.po](../Source/locales/de.po) anlegen. Den vollständigen Satz übersetzen. Bewegliche Werte als benannte Platzhalter wie `{count}` und `{key}` einsetzen. Tasten liefert `Prefs.label()`.
2. In Godot für statische Labels die Kennung direkt als Text verwenden. In Zeichenfunktionen `tr("…")` und für Mengen `tr_n("…","….other",anzahl)` aufrufen, danach mit `.format()` die Werte ersetzen. Jede Sprache verwendet ihre eigene Gettext-Pluralregel. Bei zwischengespeicherten Inhalten auf `Lang.changed` reagieren. Namen, Eingaben und Chattexte unverändert wiedergeben.
3. Eine weitere UTF-8-Datei als `Source/locales/<Sprache>.po` mit passender Language- und Plural-Forms-Angabe anlegen. Der Editor sieht die Dateien über den Verweis in `Source/godot/locales`. Der Export registriert alle PO-Dateien in der temporären Projektkopie für alle drei Plattformen. Fehlende Einträge weglassen.
4. Zum Prüfen eine zweite Sprache nur in einer lokalen Projektkopie unter `Temp/` anlegen. Lange Texte mit Umlauten, einen fehlenden Eintrag, eine regionale Variante und die Einzahl und Mehrzahl prüfen. Im geöffneten Menü wechseln und anschließend die gespeicherte Wahl beim Neustart prüfen.

Die Humanoids Administration verwendet vorerst die deutschen Katalogfelder.

## Katalog

Die bestehenden Schlüssel in `catalog.ids` ergeben die Kennungen `item.<Schlüssel>` und `item.<Schlüssel>.info`. Die deutschen Felder `name` und `info` im JSON bleiben für die Humanoids Administration erhalten. Rezepte und Aufträge zeigen das Ergebnis anhand der Ausgabe-ID an. Beim Braten setzt `recipe.roast` den Fisch aus der Rezept-ID ein.
