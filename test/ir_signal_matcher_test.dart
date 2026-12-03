import 'package:flutter_test/flutter_test.dart';
import 'package:irblaster_controller/ir/protocols/rc5.dart';
import 'package:irblaster_controller/ir_finder/ir_finder_models.dart';
import 'package:irblaster_controller/ir_finder/ir_signal_matcher.dart';
import 'package:irblaster_controller/utils/db_button_import.dart';

List<int> _necPattern(String hex) {
  final value = int.parse(hex, radix: 16);
  final out = <int>[9000, 4500];
  for (var i = 31; i >= 0; i--) {
    out.add(560);
    out.add(((value >> i) & 1) == 1 ? 1680 : 560);
  }
  out.add(560);
  return out;
}

/// App-format NEC packet: address byte, inverted address, command, inverted
/// command, each already in transmission order (MSB-first hex).
List<int> _necStandard({
  required int address,
  required int command,
}) {
  final value = (address << 24) |
      ((~address & 0xFF) << 16) |
      (command << 8) |
      (~command & 0xFF);
  return _necPattern(value.toRadixString(16).padLeft(8, '0'));
}

/// App-format NECext packet: 16-bit address, command, inverted command.
List<int> _necExtended({required int address, required int command}) {
  final value = ((address & 0xFFFF) << 16) | (command << 8) | (~command & 0xFF);
  return _necPattern(value.toRadixString(16).padLeft(8, '0'));
}

List<int> _withRepeatFrames(List<int> frame, int count) {
  final out = <int>[...frame];
  for (var i = 0; i < count; i++) {
    out.addAll(<int>[40000, 9000, 2250, 560]);
  }
  return out;
}

/// Parses an app `rawData` string (space-separated microseconds).
List<int> _rawPattern(String raw) => raw
    .split(RegExp(r'\s+'))
    .where((s) => s.isNotEmpty)
    .map(int.parse)
    .toList(growable: false);

/// Real captures received with the Philips OVU412000/00 MCE eHome receiver.
/// These are anonymised test fixtures: only pulse/space timings and the decoded
/// values are relevant, no device identifiers or user data are included.
const _kaminAnAusRaw =
    '9050 4450 600 1650 600 1650 550 1700 550 550 600 1650 600 1650 600 1650 '
    '550 600 550 550 600 550 550 550 600 1650 600 550 600 550 550 550 600 1650 '
    '600 1650 550 600 550 550 600 550 600 500 600 1650 600 550 600 1650 550 550 '
    '600 1650 600 1650 600 1650 600 1650 550 600 550 1650 600 550 600 40150 '
    '9000 2200 600';
const _kaminAnAusNeuRaw =
    '9000 4450 600 1650 550 1700 550 1700 550 550 600 1650 600 1650 600 1650 '
    '550 600 550 550 600 550 550 550 600 1650 600 550 550 600 550 550 600 1650 '
    '600 1650 550 600 550 550 600 550 550 550 600 1650 600 550 550 1700 550 550 '
    '600 1650 600 1650 600 1650 600 1650 550 550 600 1650 600 550 550 40200 '
    '9000 2200 600';
const _kaminBacklightRaw =
    '9050 4450 550 1750 500 1750 500 1700 550 550 650 1600 650 1650 500 1750 '
    '550 500 650 500 650 500 550 550 600 1700 600 500 550 550 600 550 550 1750 '
    '550 1650 600 500 600 1700 600 1600 650 500 550 550 600 1650 650 1600 650 500 '
    '550 1650 650 500 600 550 550 1700 600 1600 650 500 550 600 550 40150 9050 '
    '2200 650 96450 9050 2200 650 96500 9000 2200 600';

/// The pattern the app sends for an RC5 database code: the code goes through
/// the same import and encoder as a button imported from the database.
List<int> _rc5PatternFromDb(String hexcode) {
  final button = buildButtonFromDbRow(
    IrDbKeyCandidate(id: 1, protocol: 'RC5', hexcode: hexcode, label: 'KEY'),
  )!;
  return const Rc5ProtocolEncoder().encode(
      <String, dynamic>{...?button.protocolParams, 'toggle': false}).pattern;
}

void main() {
  group('IrSignalDecoder', () {
    test('decodes NEC codes, also after 16 us quantisation', () {
      for (final hex in <String>['10EFD02F', '00FF12ED']) {
        final exact = IrSignalDecoder.decode(_necPattern(hex));
        expect(exact?.protocol, 'NEC');
        expect(exact?.hexcode, hex);

        final quantised =
            _necPattern(hex).map((us) => (us ~/ 16) * 16).toList();
        expect(IrSignalDecoder.decode(quantised)?.hexcode, hex);
      }
    });

    test('validates standard NEC address/command and their inverses', () {
      final decoded = IrSignalDecoder.decode(
        _necStandard(address: 0x10, command: 0xD0),
      );
      expect(decoded?.protocol, 'NEC');
      expect(decoded?.hexcode, '10EFD02F');
      expect(decoded?.address, 0x10);
      expect(decoded?.inverseAddress, 0xEF);
      expect(decoded?.command, 0xD0);
      expect(decoded?.inverseCommand, 0x2F);
      expect(decoded?.repeatCount, 0);
      expect(decoded?.isExtended, isFalse);
      expect(decoded?.toJson(), <String, dynamic>{
        'protocol': 'NEC',
        'hexcode': '10EFD02F',
        'address': 0x10,
        'command': 0xD0,
        'inverseAddress': 0xEF,
        'inverseCommand': 0x2F,
        'repeatCount': 0,
        'isExtended': false,
      });
    });

    test('recognises NECext with a 16-bit address', () {
      final decoded = IrSignalDecoder.decode(
        _necExtended(address: 0x1234, command: 0x56),
      );
      expect(decoded?.protocol, 'NECext');
      expect(decoded?.hexcode, '123456A9');
      expect(decoded?.address, 0x1234);
      expect(decoded?.inverseAddress, isNull);
      expect(decoded?.command, 0x56);
      expect(decoded?.inverseCommand, 0xA9);
      expect(decoded?.isExtended, isTrue);
    });

    test('rejects NEC frames whose command inverse is wrong', () {
      // Command 0xD0, but inverse is 0x2E instead of 0x2F.
      expect(
        IrSignalDecoder.decode(_necPattern('10EFD02E')),
        isNull,
      );
      // Same for an extended address where only the command pair is checked.
      expect(
        IrSignalDecoder.decode(_necPattern('123456A8')),
        isNull,
      );
    });

    test('counts appended NEC repeat frames without changing the code', () {
      final frame = _necStandard(address: 0x10, command: 0xD0);
      final decoded = IrSignalDecoder.decode(_withRepeatFrames(frame, 2));
      expect(decoded?.protocol, 'NEC');
      expect(decoded?.hexcode, '10EFD02F');
      expect(decoded?.repeatCount, 2);
    });

    test('counts repeated full NEC frames with the same code', () {
      final frame = _necStandard(address: 0x10, command: 0xD0);
      final decoded = IrSignalDecoder.decode(
        <int>[...frame, 40000, ...frame],
      );
      expect(decoded?.hexcode, '10EFD02F');
      expect(decoded?.repeatCount, 1);
    });

    test('keeps two different NEC codes in one capture as raw', () {
      final a = _necStandard(address: 0x10, command: 0xD0);
      final b = _necStandard(address: 0x10, command: 0x2F);
      expect(
        IrSignalDecoder.decode(<int>[...a, 40000, ...b]),
        isNull,
      );
    });

    test('a repeat-only NEC frame has no address/command and stays raw', () {
      expect(
        IrSignalDecoder.decode(const <int>[9000, 2250, 560]),
        isNull,
      );
    });

    test('stores structured NEC data next to an unchanged raw backup', () {
      final frame = _necStandard(address: 0x10, command: 0xD0);
      final raw = frame.join(' ');
      final decoded = IrSignalDecoder.decode(frame);
      final metadata = structuredSignalMetadata(decoded, raw);

      expect(metadata?['rawBackup'], raw);
      expect(frame.join(' '), raw);
      final structured =
          (metadata?['decodedSignal'] as Map).cast<String, dynamic>();
      expect(structured['protocol'], 'NEC');
      expect(structured['hexcode'], '10EFD02F');
      expect(structured['address'], 0x10);
      expect(structured['command'], 0xD0);
      expect(structured['inverseAddress'], 0xEF);
      expect(structured['inverseCommand'], 0x2F);

      // Unrecognised captures stay raw-only.
      expect(structuredSignalMetadata(null, raw), isNull);
    });

    test('decodes real Philips captures (Kamin) and preserves raw backup', () {
      // Anonymised real-world timings captured with the Philips MCE receiver.
      const cases = <Map<String, Object>>[
        <String, Object>{
          'raw': _kaminAnAusRaw,
          'hex': 'EE11857A',
          'address': 0xEE,
          'command': 0x85,
          'repeats': 1,
        },
        <String, Object>{
          'raw': _kaminAnAusNeuRaw,
          'hex': 'EE11857A',
          'address': 0xEE,
          'command': 0x85,
          'repeats': 1,
        },
        <String, Object>{
          'raw': _kaminBacklightRaw,
          'hex': 'EE11B34C',
          'address': 0xEE,
          'command': 0xB3,
          'repeats': 3,
        },
      ];

      for (final c in cases) {
        final raw = c['raw']! as String;
        final expectedHex = c['hex']! as String;
        final expectedAddress = c['address']! as int;
        final expectedCommand = c['command']! as int;
        final expectedRepeats = c['repeats']! as int;

        final decoded = IrSignalDecoder.decode(_rawPattern(raw));
        expect(decoded?.protocol, 'NEC', reason: expectedHex);
        expect(decoded?.hexcode, expectedHex);
        expect(decoded?.address, expectedAddress);
        expect(decoded?.inverseAddress, 0x11);
        expect(decoded?.command, expectedCommand);
        expect(decoded?.inverseCommand, (~expectedCommand) & 0xFF);
        expect(decoded?.repeatCount, expectedRepeats);
        expect(decoded?.isExtended, isFalse);

        // The structured metadata must contain the untouched raw capture.
        final metadata = structuredSignalMetadata(decoded, raw);
        expect(metadata?['rawBackup'], raw);
        final structured =
            (metadata?['decodedSignal'] as Map).cast<String, dynamic>();
        expect(structured['hexcode'], expectedHex);
        expect(structured['address'], expectedAddress);
        expect(structured['command'], expectedCommand);
      }
    });

    test('decodes RC5 captured from a USB dongle (TV power, address 1)', () {
      // Two captures of the same button; the last entry is the inter-frame gap.
      const captures = <List<int>>[
        <int>[
          896, 864, 1792, 864, 896, 864, 896, 864, 896, 864, 896, 1744, //
          1792, 864, 912, 1744, 896, 864, 1792, 864, 896, 91072,
        ],
        <int>[
          896, 864, 896, 864, 1792, 848, 912, 848, 912, 848, 912, 1728, //
          1792, 864, 912, 1744, 912, 848, 1792, 864, 912, 91104,
        ],
      ];
      for (final capture in captures) {
        final decoded = IrSignalDecoder.decode(capture);
        expect(decoded?.protocol, 'RC5');
        expect(decoded?.hexcode, '84C');
        expect(decoded?.address, 1);
        expect(decoded?.command, 12);
      }
    });

    test('02E and 82E are different RC5 commands and do not match each other',
        () {
      // In the database the field bit (0x800) selects commands 0..63; without it
      // the command is 64..127. 02E is address 0 command 110, 82E is command 46.
      final low = IrSignalDecoder.decode(_rc5PatternFromDb('02E'));
      final high = IrSignalDecoder.decode(_rc5PatternFromDb('82E'));
      expect(low?.hexcode, '02E');
      expect(low?.command, 110);
      expect(high?.hexcode, '82E');
      expect(high?.command, 46);
      expect(low?.key, isNot(high?.key));

      // The database lookup asks for exactly the decoded code, nothing else.
      final query = RemoteIdsQuery(<DecodedIrSignal>[low!]);
      expect(
          query.sql, 'SELECT id FROM keys WHERE protocol = ? AND hexcode = ?');
      expect(query.args, <Object?>['RC5', '02E']);
    });

    test('RC5 codes survive the database import and encoder unchanged', () {
      for (final hex in <String>['000', '04C', '7FF', '800', '84C', 'FFF']) {
        expect(IrSignalDecoder.decode(_rc5PatternFromDb(hex))?.hexcode, hex,
            reason: hex);
      }
    });

    test('a query for several learned buttons requires every code', () {
      final query = RemoteIdsQuery(const <DecodedIrSignal>[
        DecodedIrSignal(protocol: 'RC5', hexcode: '84C'),
        DecodedIrSignal(protocol: 'NEC', hexcode: '10EFD02F'),
      ]);
      expect(
        query.sql,
        'SELECT id FROM keys WHERE protocol = ? AND hexcode = ? INTERSECT '
        'SELECT id FROM keys WHERE protocol = ? AND hexcode = ?',
      );
      expect(query.args, <Object?>['RC5', '84C', 'NEC', '10EFD02F']);
    });

    test('rejects patterns that are neither NEC nor RC5', () {
      expect(IrSignalDecoder.decode(const <int>[100, 100, 100]), isNull);
      expect(
        IrSignalDecoder.decode(_necPattern('10EFD02F').sublist(0, 40)),
        isNull,
      );
    });

    test('the same code learned twice has the same key', () {
      final a = IrSignalDecoder.decode(_necPattern('10EFD02F'));
      final b = IrSignalDecoder.decode(_necPattern('10EFD02F'));
      final c = IrSignalDecoder.decode(_necPattern('00FF12ED'));
      expect(a?.key, b?.key);
      expect(a?.key, isNot(c?.key));
    });
  });
}
