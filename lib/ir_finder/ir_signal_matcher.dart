/// Identifies a learned raw IR pattern (NEC and RC5) and describes the matching
/// codes found in the database. Pure Dart, no Flutter or database dependency.
library;

/// A learned signal translated to the `(protocol, hexcode)` form used by the
/// `keys` table of the bundled database.
class DecodedIrSignal {
  const DecodedIrSignal({
    required this.protocol,
    required this.hexcode,
    this.address,
    this.command,
    this.inverseAddress,
    this.inverseCommand,
    this.repeatCount = 0,
    this.isExtended = false,
  });

  /// Protocol exactly as stored in `keys.protocol` (e.g. `NEC`, `RC5`).
  /// Extended NEC frames use `NECext`.
  final String protocol;

  /// The exact code as stored in `keys.hexcode`. Lookups match it exactly: for
  /// RC5 the field bit is part of the code, so `02E` and `82E` are different
  /// commands and never match each other.
  final String hexcode;

  /// For RC5 the 5-bit address and 7-bit command (field bit applied). For NEC
  /// the 8-bit address, for NECext the 16-bit address.
  final int? address;
  final int? command;

  /// The inverted address byte of a standard NEC frame (null for NECext/RC5).
  final int? inverseAddress;

  /// The inverted command byte. NEC and NECext frames are only accepted when
  /// this is the exact one's complement of [command].
  final int? inverseCommand;

  /// Number of additional repeat frames appended to the first full frame.
  /// A repeat-only capture has no address/command and is not decoded.
  final int repeatCount;

  /// True for NECext, where the 16-bit address has no inverted copy.
  final bool isExtended;

  /// Identifies the exact code, so the same button learned twice counts once.
  String get key => keyFor(protocol, hexcode);

  /// Structured metadata for storage next to the untouched raw capture.
  Map<String, dynamic> toJson() => <String, dynamic>{
        'protocol': protocol,
        'hexcode': hexcode,
        if (address != null) 'address': address,
        if (command != null) 'command': command,
        if (inverseAddress != null) 'inverseAddress': inverseAddress,
        if (inverseCommand != null) 'inverseCommand': inverseCommand,
        'repeatCount': repeatCount,
        'isExtended': isExtended,
      };

  /// The same identity for a database row (`keys.protocol`, `keys.hexcode`).
  static String keyFor(String protocol, String hexcode) =>
      '${protocol.trim().toUpperCase()}|${hexcode.trim().toUpperCase()}';
}

/// Metadata stored on a learned raw button next to the untouched capture.
/// Returns null for unrecognised signals so they stay raw-only.
Map<String, dynamic>? structuredSignalMetadata(
  DecodedIrSignal? decoded,
  String rawPattern,
) {
  if (decoded == null) return null;
  return <String, dynamic>{
    'rawBackup': rawPattern,
    'decodedSignal': decoded.toJson(),
  };
}

class IrDbBrandMatch {
  const IrDbBrandMatch({
    required this.brand,
    required this.modelCount,
    required this.sampleModels,
  });

  final String brand;
  final int modelCount;
  final List<String> sampleModels;
}

/// One database model (and the remote id holding the matching code).
class IrDbModelMatch {
  const IrDbModelMatch({required this.model, required this.remoteId});

  final String model;
  final int remoteId;
}

class IrDbSignalMatches {
  const IrDbSignalMatches({
    required this.totalBrands,
    required this.totalModels,
    required this.commonLabels,
    required this.brands,
  });

  static const IrDbSignalMatches empty = IrDbSignalMatches(
    totalBrands: 0,
    totalModels: 0,
    commonLabels: <String>[],
    brands: <IrDbBrandMatch>[],
  );

  final int totalBrands;
  final int totalModels;

  /// Most common button labels for this code (e.g. `POWER`).
  final List<String> commonLabels;

  /// Brands with the most matching models, best first.
  final List<IrDbBrandMatch> brands;
}

/// SQL (`SELECT id FROM keys ... INTERSECT ...`) for the ids of the database
/// remotes that contain every one of [codes], each matched by its exact
/// protocol and hexcode.
class RemoteIdsQuery {
  RemoteIdsQuery(List<DecodedIrSignal> codes)
      : sql = List<String>.filled(
          codes.length,
          'SELECT id FROM keys WHERE protocol = ? AND hexcode = ?',
        ).join(' INTERSECT '),
        args = <Object?>[
          for (final code in codes) ...<Object?>[code.protocol, code.hexcode],
        ];

  final String sql;
  final List<Object?> args;
}

class IrSignalDecoder {
  const IrSignalDecoder._();

  /// Pattern is `mark, space, mark, ...` in microseconds. Returns null when the
  /// signal is not a recognised NEC, NECext or RC5 frame.
  static DecodedIrSignal? decode(List<int> pattern) {
    return _decodeNec(pattern) ?? _decodeRc5(pattern);
  }

  static bool _within(int v, int lo, int hi) => v >= lo && v <= hi;

  static bool _isNecMark(int v) => _within(v, 7000, 11500);

  static bool _isNecPreambleSpace(int v) => _within(v, 3200, 6000);

  static bool _isNecBitMark(int v) => _within(v, 300, 900);

  static bool _isNecRepeatSpace(int v) => _within(v, 1400, 3000);

  // NEC/NECext: 9 ms mark, 4.5 ms space, then 32 bits (562 us mark + 562 us
  // space for 0, 1687 us space for 1). The database stores the 32 bits as 8 hex
  // digits in transmission order. Standard NEC carries address + inverted
  // address + command + inverted command; NECext carries a 16-bit address and
  // only validates the command/inverted-command pair. Repeat frames (9 ms mark
  // + 2250 us space + 562 us mark) carry no data and are counted, never decoded
  // on their own.
  static DecodedIrSignal? _decodeNec(List<int> p) {
    final frame = _readNecFrame(p, 0);
    if (frame == null) return null;

    var index = frame.nextIndex;
    var repeatCount = 0;
    while (index < p.length) {
      // A frame always ends with a mark, so the next entry is the inter-frame
      // gap (which may be the padded end gap of a single frame).
      index++;
      if (index >= p.length) break;
      if (!_isNecMark(p[index])) break; // trailing noise, keep the valid frame

      // Standard NEC repeat frame: 9 ms mark, 2250 us space, 562 us mark.
      if (index + 2 < p.length &&
          _isNecRepeatSpace(p[index + 1]) &&
          _isNecBitMark(p[index + 2])) {
        repeatCount++;
        index += 3;
        continue;
      }

      // Some remotes repeat the complete data frame instead of the short repeat
      // frame. Only count it when it carries exactly the same code; two
      // different codes in one capture are ambiguous and stay raw.
      if (index + 1 < p.length && _isNecPreambleSpace(p[index + 1])) {
        final again = _readNecFrame(p, index);
        if (again == null || again.value != frame.value) return null;
        repeatCount++;
        index = again.nextIndex;
        continue;
      }

      break;
    }

    final value = frame.value;
    final addressByte = (value >> 24) & 0xFF;
    final inverseAddressByte = (value >> 16) & 0xFF;
    final commandByte = (value >> 8) & 0xFF;
    final inverseCommandByte = value & 0xFF;

    // The command pair must always validate, otherwise this is not NEC.
    if ((commandByte ^ inverseCommandByte) != 0xFF) return null;

    final hex = value.toRadixString(16).toUpperCase().padLeft(8, '0');
    if ((addressByte ^ inverseAddressByte) == 0xFF) {
      return DecodedIrSignal(
        protocol: 'NEC',
        hexcode: hex,
        address: addressByte,
        command: commandByte,
        inverseAddress: inverseAddressByte,
        inverseCommand: inverseCommandByte,
        repeatCount: repeatCount,
      );
    }

    // Address pair is not inverted: this is an extended NEC frame with a
    // 16-bit address. The command pair has already been validated.
    return DecodedIrSignal(
      protocol: 'NECext',
      hexcode: hex,
      address: (value >> 16) & 0xFFFF,
      command: commandByte,
      inverseCommand: inverseCommandByte,
      repeatCount: repeatCount,
      isExtended: true,
    );
  }

  static _NecFrame? _readNecFrame(List<int> p, int start) {
    // 2 preamble entries + 32 x (mark, space) = 66. The trailing mark is
    // optional because a truncated capture may end directly after the last
    // bit's space.
    if (start < 0 || start + 66 > p.length) return null;
    if (!_isNecMark(p[start]) || !_isNecPreambleSpace(p[start + 1])) {
      return null;
    }

    var value = 0;
    for (var i = 0; i < 32; i++) {
      final mark = p[start + 2 + 2 * i];
      final space = p[start + 3 + 2 * i];
      if (!_isNecBitMark(mark)) return null;
      final int bit;
      if (_within(space, 300, 1124)) {
        bit = 0;
      } else if (_within(space, 1125, 2400)) {
        bit = 1;
      } else {
        return null;
      }
      value = (value << 1) | bit;
    }

    var next = start + 66;
    if (next < p.length) {
      if (_isNecBitMark(p[next])) {
        next++; // trailing mark
      } else if (p[next] < 1500) {
        // A short value where the trailing mark or the inter-frame gap belongs
        // means the frame timing is broken.
        return null;
      }
    }
    return _NecFrame(value, next);
  }

  // RC5: 14 Manchester bits of 889 us half-bits: start(1), field, toggle,
  // address(5), command(6). The database stores field + address + command as
  // 3 hex digits (the toggle bit is not part of the code). Only that exact code
  // is returned: the field bit selects command 0..63 or 64..127.
  static DecodedIrSignal? _decodeRc5(List<int> p) {
    if (p.length < 10) return null;
    final halves = <int>[0]; // the idle half of the start bit is not transmitted
    var level = 1;
    for (final d in p) {
      final int n;
      if (_within(d, 600, 1150)) {
        n = 1;
      } else if (_within(d, 1500, 2100)) {
        n = 2;
      } else if (d > 3000) {
        break; // inter-frame gap
      } else {
        return null;
      }
      for (var i = 0; i < n; i++) {
        halves.add(level);
      }
      level ^= 1;
    }
    if (halves.length < 27) return null;
    if (halves.length == 27) halves.add(0); // last half merged into the gap

    final bits = <int>[];
    for (var i = 0; i < 28; i += 2) {
      final a = halves[i];
      final b = halves[i + 1];
      if (a == 0 && b == 1) {
        bits.add(1);
      } else if (a == 1 && b == 0) {
        bits.add(0);
      } else {
        return null;
      }
    }
    if (bits[0] != 1) return null;

    var payload = 0; // address (5 bits) + command (6 bits)
    for (var i = 3; i < 14; i++) {
      payload = (payload << 1) | bits[i];
    }
    final field = bits[1];
    // Same packing as the database and Rc5ProtocolEncoder: bit 11 is the field
    // bit (1 for commands 0..63), then address (5 bits) and command (6 bits).
    final value = (field << 11) | payload;
    final address = payload >> 6;
    final command = (payload & 0x3F) + (field == 0 ? 0x40 : 0);
    return DecodedIrSignal(
      protocol: 'RC5',
      hexcode: value.toRadixString(16).toUpperCase().padLeft(3, '0'),
      address: address,
      command: command,
    );
  }
}

class _NecFrame {
  const _NecFrame(this.value, this.nextIndex);

  final int value;

  /// Index of the inter-frame gap (or the end of the pattern).
  final int nextIndex;
}
