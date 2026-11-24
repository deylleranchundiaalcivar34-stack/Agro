import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// El texto editable debe ser UTF-8 valido y no contener caracteres de reemplazo.
void main() {
  test('editable source text is valid UTF-8', () {
    final files = <File>[
      ...Directory('lib').listSync(recursive: true).whereType<File>().where((file) => file.path.endsWith('.dart')),
      ...Directory('test').listSync(recursive: true).whereType<File>().where((file) => file.path.endsWith('.dart')),
      File('pubspec.yaml'), File('README.md'),
    ];
    final invalid = <String>[];
    for (final file in files) {
      try {
        if (utf8.decode(file.readAsBytesSync(), allowMalformed: false).contains('\uFFFD')) invalid.add(file.path);
      } on FormatException { invalid.add(file.path); }
    }
    expect(invalid, isEmpty);
  });
}
