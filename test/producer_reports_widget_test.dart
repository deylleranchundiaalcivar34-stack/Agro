import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:proyecto_agro/core/constants/app_routes.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/core/router/app_router.dart';
import 'package:proyecto_agro/features/admin/data/models/admin_statistics.dart';
import 'package:proyecto_agro/features/auth/data/repositories/profile_repository.dart';
import 'package:proyecto_agro/features/auth/presentation/viewmodels/auth_viewmodel.dart';
import 'package:proyecto_agro/features/profile/presentation/widgets/account_navigation_drawer.dart';
import 'package:proyecto_agro/features/producer_reports/data/producer_reports_service.dart';
import 'package:proyecto_agro/features/producer_reports/presentation/producer_reports_view.dart';
import 'package:proyecto_agro/features/producer_reports/presentation/producer_reports_viewmodel.dart';

import 'fixtures/producer_report_fixture.dart';

class _Service extends SupabaseService {
  @override
  User? get currentUser => null;
  @override
  Stream<AuthState> get authStateChanges => const Stream.empty();
}

class _Auth extends AuthViewModel {
  _Auth(this.role)
    : super(
        supabaseService: _Service(),
        profileRepository: ProfileRepository(supabaseService: _Service()),
      );
  final UserRole role;
  String account = reportOwner;
  @override
  UserRole get selectedRole => role;
  @override
  User? get currentUser => User(
    id: account,
    appMetadata: {},
    userMetadata: {},
    aud: 'authenticated',
    createdAt: '2026-01-01T00:00:00Z',
  );
  @override
  bool get isAuthenticated => true;
  void changeAccount() {
    account = otherReportOwner;
    notifyListeners();
  }
}

void main() {
  final range = AdminReportRange(DateTime(2026, 12, 1), DateTime(2026, 12, 7));
  ProducerReportsViewModel model({ProducerReportRead? read}) =>
      ProducerReportsViewModel(
        ProducerReportsService.withTransport(
          account: () => reportOwner,
          read: read ?? (_) async => reportFixture(empty: true),
          analyze: (_) async => {},
        ),
        reportOwner,
        range: range,
      );
  Future<void> mount(
    WidgetTester tester,
    _Auth auth,
    ProducerReportsViewModel vm,
  ) async {
    addTearDown(auth.dispose);
    addTearDown(vm.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider<AuthViewModel>.value(
        value: auth,
        child: MaterialApp(
          home: ProducerReportsView(
            key: ValueKey(vm),
            owner: reportOwner,
            model: vm,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  test('rutas privadas excluyen comprador y administrador incluso en modo productor', () {
    for (final role in [UserRole.buyer, UserRole.admin]) {
      expect(
        AppRouter.roleRedirect(role, Uri.parse(AppRoutes.producerReports)),
        isNotNull,
      );
      expect(
        AppRouter.roleRedirect(
          role,
          Uri.parse('${AppRoutes.producerReports}/otro'),
          mode: AdminNavigationMode.producer,
        ),
        isNotNull,
      );
    }
    expect(
      AppRouter.roleRedirect(
        UserRole.producer,
        Uri.parse(AppRoutes.producerReports),
      ),
      isNull,
    );
  });
  testWidgets('menú solo ofrece reportes al productor real', (tester) async {
    for (final role in UserRole.values) {
      final auth = _Auth(role);
      addTearDown(auth.dispose);
      await tester.pumpWidget(
        ChangeNotifierProvider<AuthViewModel>.value(
          value: auth,
          child: const MaterialApp(
            home: Scaffold(body: AccountNavigationDrawer()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Reportes y análisis'),
        role == UserRole.producer ? findsOneWidget : findsNothing,
      );
    }
  });
  testWidgets('vacío real, un solo encabezado y ancho 320 sin desbordamiento', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await mount(tester, _Auth(UserRole.producer), model());
    expect(find.byType(Scaffold), findsOneWidget);
    expect(find.byType(AppBar), findsOneWidget);
    expect(
      find.textContaining('Todavía no tienes publicaciones'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Inventario'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Recorridos'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
  testWidgets('contrato ausente ofrece reintento sin métricas fabricadas', (
    tester,
  ) async {
    var calls = 0;
    final vm = model(
      read: (_) async {
        calls++;
        throw ProducerReportsFailure.unavailable;
      },
    );
    await mount(tester, _Auth(UserRole.producer), vm);
    expect(
      find.textContaining('Se requiere actualizar el servidor'),
      findsOneWidget,
    );
    expect(find.text('USD 0.00'), findsNothing);
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(calls, 2);
  });
  testWidgets(
    'comprador no consulta y cambio de cuenta oculta datos ya recibidos',
    (tester) async {
      var calls = 0;
      final denied = model(
        read: (_) async {
          calls++;
          return reportFixture();
        },
      );
      await mount(tester, _Auth(UserRole.buyer), denied);
      expect(calls, 0);
      expect(find.textContaining('Acceso exclusivo'), findsOneWidget);
      final auth = _Auth(UserRole.producer);
      final vm = model(read: (_) async => reportFixture());
      await mount(tester, auth, vm);
      expect(find.text('USD 12.50'), findsOneWidget);
      auth.changeAccount();
      await tester.pumpAndSettle();
      expect(find.text('USD 12.50'), findsNothing);
      expect(find.textContaining('Acceso exclusivo'), findsOneWidget);
    },
  );
  testWidgets(
    'navegar y regresar conserva filtros y solo un Scaffold visible',
    (tester) async {
      final auth = _Auth(UserRole.producer);
      final vm = model(
        read: (p) async => reportFixture(
          start: p['p_inicio'],
          end: p['p_fin'],
          threshold: p['p_umbral'],
        ),
      );
      await mount(tester, auth, vm);
      await tester.tap(find.text('7 días'));
      await tester.pumpAndSettle();
      expect(vm.selectedDays, 7);
      final context = tester.element(find.byType(ProducerReportsView));
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Otro destino')),
        ),
      );
      await tester.pumpAndSettle();
      Navigator.of(context).pop();
      await tester.pumpAndSettle();
      expect(vm.selectedDays, 7);
      expect(find.byType(Scaffold), findsOneWidget);
      expect(find.text('Reportes y análisis'), findsOneWidget);
    },
  );
}
