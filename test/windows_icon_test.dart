import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Windows resource has separate 32-bit caption and shell layers', () {
    final bytes = File('windows/runner/resources/app_icon.ico')
        .readAsBytesSync();
    final data = ByteData.sublistView(bytes);
    int word(int offset) => data.getUint16(offset, Endian.little);
    int dword(int offset) => data.getUint32(offset, Endian.little);
    expect(dword(0), 65536);
    final sizes = <int>{};
    var next = 6 + 16 * word(4);
    for (var i = 0; i < word(4); i++) {
      final entry = 6 + i * 16;
      final size = bytes[entry] == 0 ? 256 : bytes[entry];
      expect(sizes.add(size), isTrue);
      expect(bytes[entry + 1], bytes[entry]);
      expect(word(entry + 6), 32);
      final start = dword(entry + 12);
      expect(start, next);
      next += dword(entry + 8);
      if (size >= 128) {
        expect(data.getUint32(start), 0x89504e47);
        expect(data.getUint32(start + 16), size);
        expect(data.getUint32(start + 20), size);
        expect(bytes[start + 25], 6); // PNG RGBA
      } else {
        expect(dword(start), 40);
        expect(dword(start + 4), size);
        expect(dword(start + 8), 2 * size);
        expect(word(start + 14), 32);
        final pixels = start + 40;
        final mask = pixels + 4 * size * size;
        expect(next, mask + 4 * ((size + 31) ~/ 32) * size);
        expect(bytes[pixels + 3], 0);
        expect(bytes[mask] & 128, 128);
        final center = pixels + 4 * (size ~/ 2) * size;
        expect(bytes[center + 4 * (size ~/ 8) + 2], greaterThan(225));
        expect(bytes[center + 4 * (size * 0.6).floor() + 2], lessThan(80));
      }
    }
    expect(next, bytes.length);
    expect(
      sizes,
      containsAll([
        16,
        20,
        24,
        28,
        32,
        36,
        40,
        44,
        48,
        60,
        64,
        72,
        80,
        96,
        128,
        256,
      ]),
    );
  });
}
