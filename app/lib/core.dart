import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

typedef Json = Map<String, dynamic>;
typedef _Call = Pointer<Utf8> Function(Pointer<Utf8>);

/// One local node. Each copy of the library file holds its own.
class Core {
  final _Call _call;
  final void Function(Pointer<Utf8>) _free;
  Core._(DynamicLibrary lib)
      : _call = lib.lookupFunction<_Call, _Call>('hf_call'),
        _free = lib.lookupFunction<Void Function(Pointer<Utf8>),
            void Function(Pointer<Utf8>)>('hf_free');
  Core([String? path])
      : this._(DynamicLibrary.open(
            path ?? (Platform.isWindows ? 'hopferry.dll' : 'libhopferry.so')));

  dynamic call(Json request) {
    final input = jsonEncode(request).toNativeUtf8();
    final output = _call(input);
    try {
      final result = jsonDecode(output.toDartString());
      if (result is Map && result['error'] != null) {
        throw FormatException(result['error']);
      }
      return result;
    } finally {
      malloc.free(input);
      _free(output);
    }
  }
}

final _core = Core();
dynamic invoke(Json request) => _core.call(request);
