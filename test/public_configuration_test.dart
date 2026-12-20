import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:proyecto_agro/core/constants/public_configuration.dart';
import 'package:proyecto_agro/features/splash/startup_viewmodel.dart';

void main() {
  test('incluye configuración pública sin parámetros de compilación', () {
    expect(Uri.parse(PublicConfiguration.supabaseUrl).scheme, 'https');
    expect(PublicConfiguration.supabaseAnonKey.isNotEmpty, isTrue);
  });

  test(
    'distingue configuración, conexión y sesión sin revelar detalles',
    () async {
      for (final entry in <(Object, String)>[
        (const MissingStartupConfiguration(), 'configuración pública'),
        (http.ClientException('detalle privado'), 'conectar'),
        (TimeoutException('detalle privado'), 'conectar'),
        (StateError('detalle privado'), 'sesión'),
      ]) {
        final model = StartupViewModel(
          initialize: () async => throw entry.$1,
          restoreSession: () async {},
          prepareHome: () async {},
        );
        await model.start();
        expect(model.status, StartupStatus.error);
        expect(model.errorMessage, contains(entry.$2));
        expect(model.errorMessage, isNot(contains('detalle privado')));
        model.dispose();
      }
    },
  );
}
