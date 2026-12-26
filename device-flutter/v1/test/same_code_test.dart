import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// the formatter lays the same code out differently for the two Dart versions
String _code(String path) => File(path).readAsStringSync().replaceAll(RegExp(r'[\s,]'), '');

void main() {
  test('8: 1.x and 2.x differ only in the vendor plugin', () {
    for (final file in [
      'README.md',
      'lib/hubble_device.dart',
      'lib/src/device_tokens.dart',
      'test/hubble_device_test.dart',
    ]) {
      expect(
        _code('../v1/$file'),
        _code('../v2/$file'),
        reason: file,
      );
    }
  });
}
