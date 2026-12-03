# Philips OVU412000/00 / MCE eHome (0471:060C) - Phase 5

## Ziel
Eine neue Debug-APK mit Phase-4-NEC/NECext-Erkennung bauen und auf echter Hardware
testen. Die bekannte funktionierende APK und das bestehende GitHub-Release bleiben
dabei unverändert.

## Build
- Separates Build-Verzeichnis: `D:\IR_BLASTER_phase5_build` (Kopie des Branch-Standes
  `db62815`).
- APK: `D:\IR_BLASTER_phase5_build\dist\IRBlaster-3.5.1-phase5-debug.apk`
- Paket: `org.nslabs.ir_blaster.phase5` (lokaler `applicationIdSuffix ".phase5"`),
  damit die alte App `org.nslabs.ir_blaster.debug` parallel installiert bleibt.
- Version: `3.5.1` (51), debug-signiert.
- SHA256: `376DCE6A629B6F4512290238D56D8D572B802875BF3859F13FB7F9B01397CEF8`
- Der Suffix ist nur eine lokale Build-Einstellung und nicht Teil des Quell-Branches.
- Bestehendes Release `v3.5.0-philips-debug` wurde nicht überschrieben.

## Installation / Hardware
- Erfolgreich per USB auf Redmi 24117RN76E (`fmusonyxdmssgqvg`) installiert.
- Alte App und neue Phase-5-App sind gleichzeitig installiert.
- Zum Testen des Raw-Sendens wurde die vorhandene `remotes.json` in die Phase-5-App
  übernommen.

## Verifizierte NEC-Erkennung (echte Philips-Aufnahmen)
Die folgenden Kamin-Aufnahmen stammen aus dem tatsächlichen Empfang über den
Philips-Dongle und wurden mit demselben `IrSignalDecoder` geprüft, den die App
verwendet:

| Taste | Samples | Protokoll | Hexcode | Adresse | Inv. Adr. | Kommando | Inv. Cmd. | Repeats |
|---|---:|---|---|---:|---:|---:|---:|---:|
| `AN/AUS` | 71 | NEC | `EE11857A` | `0xEE` | `0x11` | `0x85` | `0x7A` | 1 |
| `an aus neu` | 71 | NEC | `EE11857A` | `0xEE` | `0x11` | `0x85` | `0x7A` | 1 |
| `backlight` | 79 | NEC | `EE11B34C` | `0xEE` | `0x11` | `0xB3` | `0x4C` | 3 |

Damit sind Adresse, invertierte Adresse, Kommando und invertiertes Kommando jeweils
gültig; die kurzen NEC-Repeat-Frames werden korrekt gezählt.

## Auf dem Gerät verifiziert (USB)
- Ein in der Phase-5-App neu gelerntes Signal („Unbenanntes Signal“) wurde korrekt
  mit strukturierten Metadaten gespeichert:
  - `decodedSignal`: `NECext`, Hexcode `05C0609F`, Adresse `0x05C0` (1472),
    Kommando `0x60` (96), inverses Kommando `0x9F` (159), RepeatCount 1.
  - `protocol` bleibt `null`; `rawData` und `rawBackup` sind identisch
    (301 Zeichen), das Original-Raw-Signal bleibt also unverändert die
    Wiedergabequelle.
- Die zuvor exportierten Kamin-Tasten enthielten keine Metadaten, weil sie nicht in
  Phase 5 neu gelernt, sondern aus dem alten Datenstand übernommen wurden. Der
  Offline-Decoder erkennt sie trotzdem als NEC (`EE11857A` / `EE11B34C`).

## Noch zu bestätigen
- Raw-Wiedergabe über den Telefon-IR-Sender auf dem Gerät (Kamin reagiert).
- Kamin-Taste direkt in Phase 5 neu lernen und prüfen, dass auch dort
  `decodedSignal` abgelegt wird (NEC).

## Grenzen
- Philips `0471:060C` bleibt receive-only (`MCE_GEN2_NO_TX`).
- Das Senden erfolgt weiterhin über den Telefon-IR-Sender oder andere TX-fähige
  Hardware, nicht über den Philips-Dongle.
