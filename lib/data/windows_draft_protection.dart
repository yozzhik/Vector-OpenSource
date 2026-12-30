import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

final class _Blob extends Struct {
  @Uint32()
  external int length;
  external Pointer<Uint8> bytes;
}

// The optional description is null for both directions. The three unused
// arguments are entropy, reserved and prompt (no UI is allowed).
typedef _Native = Int32 Function(
  Pointer<_Blob>,
  Pointer<Void>,
  Pointer<_Blob>,
  Pointer<Void>,
  Pointer<Void>,
  Uint32,
  Pointer<_Blob>,
);
typedef _Call = int Function(
  Pointer<_Blob>,
  Pointer<Void>,
  Pointer<_Blob>,
  Pointer<Void>,
  Pointer<Void>,
  int,
  Pointer<_Blob>,
);

/// User-scoped Windows DPAPI. No machine-wide or cleartext fallback.
Uint8List protectDrafts(Uint8List bytes, {required bool seal}) {
  if (!Platform.isWindows) throw UnsupportedError('DPAPI');
  final crypt = DynamicLibrary.open('crypt32.dll')
      .lookupFunction<_Native, _Call>(
        seal ? 'CryptProtectData' : 'CryptUnprotectData',
      );
  final release = DynamicLibrary.open('kernel32.dll')
      .lookupFunction<
        Pointer<Void> Function(Pointer<Void>),
        Pointer<Void> Function(Pointer<Void>)
      >('LocalFree');
  return using((arena) {
    final input = arena<_Blob>(), output = arena<_Blob>();
    final buf = arena<Uint8>(bytes.length);
    buf.asTypedList(bytes.length).setAll(0, bytes);
    input.ref
      ..length = bytes.length
      ..bytes = buf;
    try {
      if (crypt(input, nullptr, nullptr, nullptr, nullptr, 1, output) == 0) {
        throw const FileSystemException('Не удалось защитить локальную копию');
      }
      final data = output.ref.bytes.asTypedList(output.ref.length);
      final result = Uint8List.fromList(data);
      if (!seal) data.fillRange(0, data.length, 0);
      return result;
    } finally {
      if (seal) buf.asTypedList(bytes.length).fillRange(0, bytes.length, 0);
      if (output.ref.bytes != nullptr) release(output.ref.bytes.cast());
    }
  });
}
