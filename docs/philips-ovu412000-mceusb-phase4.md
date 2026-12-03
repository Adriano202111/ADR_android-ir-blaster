# Philips OVU412000/00 / MCE eHome (0471:060C) - Phase 4

## Ziel
Empfangene Philips-Raw-Signale automatisch als NEC/NECext erkennen, die Felder
validieren und strukturiert ablegen, ohne den Raw-Pfad oder bestehende Remotes zu
verändern.

## Ergebnis
- NEC und NECext werden aus den empfangenen Mark/Space-Zeiten erkannt.
- Standard-NEC validiert Adresse, invertierte Adresse, Kommando und invertiertes
  Kommando.
- NECext (16-Bit-Adresse) validiert nur das Kommando-Paar; die Adresse hat keine
  invertierte Kopie.
- Erkannte Signale erhalten `protocolParams.decodedSignal` mit `protocol`,
  `hexcode`, `address`, `command`, Inversen und Repeat-Zähler.
- Das Original-Raw-Signal bleibt unverändert in `rawData` und zusätzlich als
  `protocolParams.rawBackup` erhalten. `protocol` bleibt `null`, damit die
  Wiedergabe weiterhin über den Raw-Pfad läuft.
- Nicht erkannte, mehrdeutige oder reine Repeat-Signale werden weiterhin nur als
  Raw-Signal gespeichert.

## Repeat-Verhalten
- Der kurze NEC-Repeat-Frame (9 ms Mark, 2,25 ms Space, 562 µs Mark) wird gezählt,
  nicht als eigenes Kommando dekodiert.
- Vollständige Wiederholungen desselben Codes werden als Repeats akzeptiert.
- Zwei unterschiedliche Codes in einer Aufnahme gelten als mehrdeutig und bleiben
  Raw.
- Eine Aufnahme, die nur aus Repeat-Frames besteht, enthält keine Adresse und kein
  Kommando und bleibt Raw.

## Implementierung
- `lib/ir_finder/ir_signal_matcher.dart`: NEC/NECext-Erkennung, Feldvalidierung,
  Repeat-Zählung, `DecodedIrSignal.toJson()` und `structuredSignalMetadata()`.
- `lib/widgets/learning_mode_screen.dart`: erkannte Codes werden beim Speichern als
  Metadaten an den unveränderten Raw-Button gehängt.
- `test/ir_signal_matcher_test.dart`: Tests für Standard-NEC, NECext, falsche
  Inversen, kurze Repeat-Frames, vollständige Wiederholungen, widersprüchliche
  Codes, reine Repeat-Frames und Raw-Backup-Metadaten.

## Tests
- `flutter test test/ir_signal_matcher_test.dart test/learned_db_import_test.dart`:
  bestanden.
- Vollständiger Flutter-Testlauf: 1871 bestanden, 7 übersprungen, 1 bekannter
  Windows-Temp-Flake in `test/gallery_picker_test.dart`, nicht Philips-bezogen.
- Android-Unit-Tests: 120 von 122 bestanden; 2 bekannte FileProvider/Robolectric-
  Fehler unter AGP 9, nicht Philips-bezogen.

## Grenzen
- Philips `0471:060C` bleibt receive-only (`MCE_GEN2_NO_TX`).
- NECext ist derzeit nicht als eigener Protokollschlüssel in der mitgelieferten
  Datenbank vorhanden. Strukturierte NECext-Codes werden gespeichert und über Raw
  wiedergegeben, matchen aber keinen Datenbankeintrag.
- Es werden keine Gerätebefehle (z. B. Kamin/Heizung) automatisch ausgeführt.
