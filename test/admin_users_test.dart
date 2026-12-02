import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/features/admin/data/models/admin_user.dart';
import 'package:proyecto_agro/features/admin/data/repositories/admin_users_repository.dart';
import 'package:proyecto_agro/features/admin/data/services/admin_users_service.dart';
import 'package:proyecto_agro/features/admin/presentation/viewmodels/admin_users_viewmodel.dart';
import 'package:proyecto_agro/features/admin/presentation/views/admin_users_view.dart';

class FakeService extends AdminUsersService {
  FakeService() : super(SupabaseService());
  bool fail = false;
  String firstName = 'Ana';
  String lastName = 'Prueba';
  String? lastRole;
  int lastOffset = -1;
  @override
  Future<Map<String, dynamic>> fetch({
    required String query,
    required String? role,
    required int offset,
    required int limit,
  }) async {
    lastRole = role;
    lastOffset = offset;
    if (fail) throw StateError('error simulado');
    return {
      'total': 26,
      'contadores': {'producer': 20, 'buyer': 5, 'admin': 1},
      'usuarios': [
        {
          'id': 'test-id',
          'nombres': firstName,
          'apellidos': lastName,
          'correo': 'ana@example.test',
          'rol': 'producer',
          'fecha_registro': '2026-01-02T00:00:00Z',
        },
      ],
    };
  }
}

// Simula una respuesta vacía sin presentar datos inventados en la interfaz.
class EmptyService extends FakeService {
  @override
  Future<Map<String, dynamic>> fetch({
    required String query,
    required String? role,
    required int offset,
    required int limit,
  }) async => {
    'total': 0,
    'contadores': {'producer': 0, 'buyer': 0, 'admin': 0},
    'usuarios': <dynamic>[],
  };
}

void main() {
  testWidgets('iniciales y buscador se adaptan sin perder el límite', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final service = FakeService();
    final model = AdminUsersViewModel(AdminUsersRepository(service));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: AdminUsersView(viewModel: model)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('AP'), findsOneWidget);
    expect(find.text('0/200'), findsNothing);
    await tester.enterText(find.byType(TextField), 'a' * 201);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text.length,
      200,
    );
    await tester.pumpAndSettle();
    service.lastName = '';
    await model.load();
    await tester.pumpAndSettle();
    expect(find.text('A'), findsOneWidget);
    service.firstName = '';
    await model.load();
    await tester.pumpAndSettle();
    expect(find.text('U'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    model.dispose();
  });
  testWidgets('muestra estado vacío ante una respuesta sin usuarios', (
    tester,
  ) async {
    final model = AdminUsersViewModel(AdminUsersRepository(EmptyService()));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: AdminUsersView(viewModel: model)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No se encontraron usuarios.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    model.dispose();
  });
  test('interpreta campos, totales globales y fecha', () {
    final user = AdminUser.fromMap({
      'id': '1',
      'nombres': 'Ana',
      'apellidos': 'Prueba',
      'correo': 'ana@example.test',
      'rol': 'admin',
      'fecha_registro': '2026-01-02T00:00:00Z',
    });
    expect(user.name, 'Ana Prueba');
    expect(user.roleLabel, 'Administrador');
    expect(user.registeredAt!.year, 2026);
  });
  test('paginación y filtro consultan al repositorio', () async {
    final service = FakeService();
    final model = AdminUsersViewModel(AdminUsersRepository(service));
    await model.load();
    expect(model.page!.counts['producer'], 20);
    await model.next();
    expect(service.lastOffset, 25);
    await model.filter('admin');
    expect(service.lastRole, 'admin');
    expect(service.lastOffset, 0);
    model.dispose();
  });
  testWidgets('muestra resultados, detalles y reintento', (tester) async {
    final service = FakeService();
    final model = AdminUsersViewModel(AdminUsersRepository(service));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: AdminUsersView(viewModel: model)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Productores: 20'), findsOneWidget);
    expect(find.text('Ana Prueba'), findsOneWidget);
    await tester.tap(find.text('Ana Prueba'));
    await tester.pumpAndSettle();
    expect(find.text('Detalle del usuario'), findsOneWidget);
    expect(find.text('Identificador: test-id'), findsOneWidget);
    await tester.tap(find.text('Cerrar'));
    await tester.pumpAndSettle();
    service.fail = true;
    await model.load();
    await tester.pumpAndSettle();
    expect(find.text('No se pudieron cargar los usuarios.'), findsOneWidget);
    service.fail = false;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.text('Ana Prueba'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    model.dispose();
  });
}
