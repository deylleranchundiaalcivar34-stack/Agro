import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// Verifica UTF-8 estricto y describe los archivos que no pueden leerse.
void main() {
  test(
    'editable source text is valid UTF-8 without replacement characters',
    () {
      final files = <File>[
        ...Directory('lib')
            .listSync(recursive: true)
            .whereType<File>()
            .where((file) => file.path.endsWith('.dart')),
        ...Directory('test')
            .listSync(recursive: true)
            .whereType<File>()
            .where((file) => file.path.endsWith('.dart')),
        File('pubspec.yaml'),
        File('README.md'),
      ];

      final problems = <String>[];
      for (final file in files) {
        try {
          final text = utf8.decode(
            file.readAsBytesSync(),
            allowMalformed: false,
          );
          if (text.contains('\uFFFD')) {
            problems.add('${file.path}: contains replacement character U+FFFD');
          }
        } on FormatException catch (error) {
          problems.add('${file.path}: invalid UTF-8: $error');
        } on FileSystemException catch (error) {
          problems.add('${file.path}: could not read file: $error');
        }
      }

      expect(problems, isEmpty, reason: problems.join('\n'));
    },
  );
}
