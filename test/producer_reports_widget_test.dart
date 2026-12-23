import 'dart:async';
import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:proyecto_agro/features/admin/data/services/admin_report_encoder.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:proyecto_agro/core/constants/app_routes.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/core/router/app_router.dart';
import 'package:proyecto_agro/core/widgets/agro_ui.dart';
import 'package:proyecto_agro/core/widgets/agro_select_field.dart';
import 'package:proyecto_agro/core/widgets/skeleton_block.dart';
import 'package:proyecto_agro/features/admin/data/models/admin_statistics.dart';
import 'package:proyecto_agro/features/auth/data/repositories/profile_repository.dart';
import 'package:proyecto_agro/features/auth/presentation/viewmodels/auth_viewmodel.dart';
import 'package:proyecto_agro/features/profile/presentation/widgets/account_navigation_drawer.dart';
import 'package:proyecto_agro/features/producer_reports/data/producer_reports_service.dart';
import 'package:proyecto_agro/features/producer_reports/presentation/producer_reports_view.dart';
import 'package:proyecto_agro/features/producer_reports/presentation/producer_reports_viewmodel.dart';
import 'package:proyecto_agro/features/producer_reports/presentation/producer_report_charts.dart';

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
  Future<void> reveal(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
  }

  final range = AdminReportRange(DateTime(2026, 12, 1), DateTime(2026, 12, 7));
  ProducerReportsViewModel model({
    ProducerReportRead? read,
    Future<Map<String, dynamic>> Function(Map<String, dynamic>)? analyze,
  }) => ProducerReportsViewModel(
    ProducerReportsService.withTransport(
      account: () => reportOwner,
      read: read ?? (_) async => reportFixture(empty: true),
      analyze: analyze ?? (_) async => {},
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
      await tester.tap(find.byKey(const Key('report-period')));
      await tester.pumpAndSettle();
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

  Map<String, dynamic> populated(Map<String, dynamic> p) {
    final fixture = reportFixture(
      start: p['p_inicio'],
      end: p['p_fin'],
      threshold: p['p_umbral'],
    );
    fixture['totales']['confirmados'] = 4;
    fixture['totales']['entregados'] = 7;
    fixture['totales']['agotados'] = 1;
    fixture['totales']['bajos'] = 2;
    fixture['totales']['alta_consulta_bajo_stock'] = 1;
    fixture['totales']['visitas_sin_vinculo'] = 2;
    fixture['totales']['visitas_aceptadas'] = 3;
    final start = DateTime.parse(p['p_inicio']);
    fixture['dias'] = [
      for (var i = 0; i < 4; i++)
        {
          'nombre': AdminReportRange.isoDate(start.add(Duration(days: i))),
          'total': i + 1,
        },
    ];
    fixture['fases'] = [
      for (final phase in ['Preventa', 'Venta directa', 'Canales alternativos'])
        {'nombre': phase, 'total': 1},
    ];
    fixture['rutas'] = [
      for (var i = 0; i < 3; i++) {'nombre': 'Recorrido $i', 'total': i + 1},
    ];
    fixture['paradas'] = [
      for (var i = 0; i < 3; i++)
        {'nombre': 'Parada pública $i', 'solicitudes': i + 1},
    ];
    fixture['horas'] = [
      for (var i = 6; i < 10; i++) {'nombre': '$i:00', 'total': i},
    ];
    return fixture;
  }

  testWidgets(
    'cuatro indicadores conservan solicitudes, confirmados y entregados distintos',
    (tester) async {
      await mount(
        tester,
        _Auth(UserRole.producer),
        model(read: (p) async => populated(p)),
      );
      for (final (label, value) in [
        ('Publicaciones visibles', '2'),
        ('Solicitudes recibidas', '5'),
        ('Pedidos confirmados', '4'),
        ('Pedidos entregados', '7'),
      ]) {
        final panel = find.ancestor(
          of: find.text(label),
          matching: find.byType(AgroPanel),
        );
        expect(
          find.descendant(of: panel, matching: find.text(value)),
          findsOneWidget,
        );
      }
      expect(find.byType(ProducerReportTimeline), findsOneWidget);
      expect(find.byKey(const Key('report-threshold')), findsNothing);
      expect(find.byTooltip('Exportar reporte'), findsOneWidget);
      expect(find.text('Guardar reporte'), findsNothing);
      expect(find.textContaining('Saldo y visibilidad actuales'), findsNothing);
      await reveal(tester, find.text('Definiciones y alcance'));
      await tester.tap(find.text('Definiciones y alcance'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining(
          'Entregado no significa entregado dentro del período',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  for (final size in [
    const Size(320, 640),
    const Size(390, 844),
    const Size(1000, 700),
  ]) {
    testWidgets('dashboard y detalles adaptables en $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final scale = size.width == 320 ? 1.8 : 1.0;
      final auth = _Auth(UserRole.producer);
      final vm = model(read: (p) async => populated(p));
      addTearDown(auth.dispose);
      addTearDown(vm.dispose);
      await tester.pumpWidget(
        ChangeNotifierProvider<AuthViewModel>.value(
          value: auth,
          child: MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(scale),
                disableAnimations: true,
              ),
              child: child!,
            ),
            home: ProducerReportsView(owner: reportOwner, model: vm),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final tab in ['Resumen', 'Inventario', 'Recorridos']) {
        await reveal(tester, find.text(tab));
        await tester.tap(find.text(tab));
        await tester.pumpAndSettle();
        if (tab == 'Inventario') {
          expect(find.byKey(const Key('report-threshold')), findsOneWidget);
          await reveal(tester, find.text('Ver productos y saldos'));
          await tester.tap(find.text('Ver productos y saldos'));
          await tester.pumpAndSettle();
          expect(
            find.textContaining('Disponible: Sin verificar'),
            findsOneWidget,
          );
          await reveal(tester, find.text('Actividad de inventario'));
          await tester.tap(find.text('Actividad de inventario'));
          await tester.pumpAndSettle();
        } else if (tab == 'Recorridos') {
          expect(find.byKey(const Key('report-threshold')), findsNothing);
          await reveal(tester, find.text('Paradas y horarios registrados'));
          await tester.tap(find.text('Paradas y horarios registrados'));
          await tester.pumpAndSettle();
          expect(find.text('Parada pública 0'), findsOneWidget);
        }
        await reveal(tester, find.text('Definiciones y alcance'));
        await tester.tap(find.text('Definiciones y alcance'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    });
  }

  testWidgets(
    'períodos, rango personalizado y umbral mantienen parámetros existentes',
    (tester) async {
      final params = <Map<String, dynamic>>[];
      final vm = model(
        read: (p) async {
          params.add(p);
          return populated(p);
        },
      );
      await mount(tester, _Auth(UserRole.producer), vm);
      for (final days in [7, 30, 90]) {
        await tester.tap(find.byKey(const Key('report-period')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('$days días').last);
        await tester.pumpAndSettle();
        expect(vm.range.days, days);
        expect(vm.selectedDays, days);
        expect(
          params.last['p_inicio'],
          AdminReportRange.isoDate(vm.range.start),
        );
        expect(params.last['p_fin'], AdminReportRange.isoDate(vm.range.end));
      }
      await tester.tap(find.byKey(const Key('report-period')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Personalizado'));
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.byType(DateRangePickerDialog))).pop(
        DateTimeRange(
          start: DateTime(2026, 11, 1),
          end: DateTime(2026, 11, 10),
        ),
      );
      await tester.pumpAndSettle();
      expect(vm.selectedDays, isNull);
      expect(vm.range.days, 10);
      expect(params.last['p_inicio'], '2026-11-01');
      expect(params.last['p_fin'], '2026-11-10');
      await tester.tap(find.text('Inventario'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('report-threshold')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('30%'));
      await tester.pumpAndSettle();
      expect(vm.threshold, 30);
      expect(params.last['p_umbral'], 30);
      expect(vm.range.label, '2026-11-01 a 2026-11-10');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'exportación del encabezado conserva archivos y alcance en Excel y CSV',
    (tester) async {
      const channel = MethodChannel('agro/admin_report_files');
      final calls = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await mount(
        tester,
        _Auth(UserRole.producer),
        model(read: (p) async => populated(p)),
      );
      await tester.tap(find.byTooltip('Exportar reporte'));
      await tester.pumpAndSettle();
      expect(find.text('Guardar reporte'), findsOneWidget);
      await tester.tap(find.text('Guardar reporte'));
      await tester.pumpAndSettle();
      expect(calls.single.arguments['name'], endsWith('.xlsx'));
      final zip = ZipDecoder().decodeBytes(
        List<int>.from(calls.single.arguments['bytes']),
      );
      final sheet = utf8.decode(
        zip.findFile('xl/worksheets/sheet1.xml')!.content,
      );
      expect(sheet, contains('2026-12-01 a 2026-12-07'));
      expect(sheet, contains('Sin verificar'));
      expect(sheet, contains('20%'));
      await tester.tap(find.byTooltip('Exportar reporte'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(AgroSelectField<AdminReportFormat>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('CSV (.csv)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guardar reporte'));
      await tester.pumpAndSettle();
      expect(calls.last.arguments['name'], endsWith('.csv'));
      final csv = utf8.decode(List<int>.from(calls.last.arguments['bytes']));
      expect(csv, contains('2026-12-01 a 2026-12-07'));
      expect(csv, contains('Sin verificar'));
      expect(csv, contains('20%'));
      expect(csv, contains('12.5'));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'cambio de cuenta con panel de exportación abierto no escribe archivos',
    (tester) async {
      const channel = MethodChannel('agro/admin_report_files');
      var writes = 0;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async {
        writes++;
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final auth = _Auth(UserRole.producer);
      await mount(tester, auth, model(read: (p) async => populated(p)));
      await tester.tap(find.byTooltip('Exportar reporte'));
      await tester.pumpAndSettle();
      auth.changeAccount();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guardar reporte'));
      await tester.pumpAndSettle();
      expect(writes, 0);
      expect(find.textContaining('Acceso exclusivo'), findsOneWidget);
    },
  );

  testWidgets(
    'Gemini muestra tarjetas, conserva cifras del servidor y descarta orientación al filtrar',
    (tester) async {
      var calls = 0;
      final vm = model(
        read: (p) async => populated(p),
        analyze: (body) async {
          calls++;
          expect(body.keys, isNot(contains('totales')));
          return {
            'context': {
              'inicio': body['start'],
              'fin': body['end'],
              'umbral': body['threshold'],
            },
            'recommendations': [
              'Verifica el inventario de 9 publicaciones sin saldo conciliado; un saldo desconocido no equivale a cero.',
              'Se finalizaron 2 recorridos en el período. Revisa ese historial al organizar próximas salidas; no permite deducir paradas rentables.',
              'Orientación sin un destino estructurado en el contrato.',
            ],
          };
        },
      );
      await mount(tester, _Auth(UserRole.producer), vm);
      expect(calls, 0);
      await reveal(tester, find.text('Analizar mi actividad con IA'));
      await tester.tap(find.text('Analizar mi actividad con IA'));
      await tester.pumpAndSettle();
      expect(calls, 1);
      expect(find.textContaining('9 publicaciones'), findsWidgets);
      expect(find.text('Verificar inventarios'), findsWidgets);
      expect(find.text('Planificar recorridos'), findsOneWidget);
      expect(find.text('Orientación comercial'), findsOneWidget);
      expect(find.text('Consultar actividad relacionada'), findsNWidgets(2));
      await reveal(tester, find.byKey(const Key('report-period')));
      await tester.tap(find.byKey(const Key('report-period')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('7 días'));
      await tester.pumpAndSettle();
      expect(find.text('Planificar recorridos'), findsNothing);
      expect(calls, 1);
    },
  );

  testWidgets(
    'Gemini conserva estados sin orientación, cuota y carga sin fabricar recomendaciones',
    (tester) async {
      var calls = 0;
      final pending = Completer<Map<String, dynamic>>();
      final vm = model(
        read: (p) async => populated(p),
        analyze: (body) {
          calls++;
          if (calls == 1) throw ProducerReportsFailure.quota;
          return pending.future;
        },
      );
      await mount(tester, _Auth(UserRole.producer), vm);
      await reveal(tester, find.text('Analizar mi actividad con IA'));
      await tester.tap(find.text('Analizar mi actividad con IA'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Límite de consultas'), findsOneWidget);
      await tester.tap(find.text('Analizar mi actividad con IA'));
      await tester.pump();
      expect(find.text('Analizando…'), findsOneWidget);
      expect(find.byType(SkeletonBlock), findsOneWidget);
      pending.complete({
        'context': {'inicio': '2026-12-01', 'fin': '2026-12-07', 'umbral': 20},
        'recommendations': [],
      });
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Información insuficiente para ofrecer'),
        findsOneWidget,
      );
      expect(find.text('Consultar actividad relacionada'), findsNothing);
    },
  );

  testWidgets(
    'productos y recomendaciones navegan a destinos existentes y regresan',
    (tester) async {
      final auth = _Auth(UserRole.producer);
      final vm = model(
        read: (p) async => populated(p),
        analyze: (body) async => {
          'context': {
            'inicio': body['start'],
            'fin': body['end'],
            'umbral': body['threshold'],
          },
          'recommendations': [
            'Se finalizaron 2 recorridos en el período. Revisa ese historial al organizar próximas salidas.',
          ],
        },
      );
      addTearDown(auth.dispose);
      addTearDown(vm.dispose);
      final router = GoRouter(
        initialLocation: '/reports',
        routes: [
          GoRoute(
            path: '/reports',
            builder: (_, _) =>
                ProducerReportsView(owner: reportOwner, model: vm),
          ),
          for (final path in ['/products/:id', '/profile/recorridos'])
            GoRoute(
              path: path,
              builder: (_, state) =>
                  Scaffold(body: Text('Destino ${state.uri}')),
            ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ChangeNotifierProvider<AuthViewModel>.value(
          value: auth,
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Inventario'));
      await tester.pumpAndSettle();
      await reveal(tester, find.text('Ver productos y saldos'));
      await tester.tap(find.text('Ver productos y saldos'));
      await tester.pumpAndSettle();
      await reveal(tester, find.text('Mora'));
      await tester.tap(find.text('Mora'));
      await tester.pumpAndSettle();
      expect(find.text('Destino /products/p1'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      expect(vm.threshold, 20);
      await reveal(tester, find.text('Analizar mi actividad con IA'));
      await tester.tap(find.text('Analizar mi actividad con IA'));
      await tester.pumpAndSettle();
      await reveal(tester, find.text('Consultar actividad relacionada'));
      await tester.tap(find.text('Consultar actividad relacionada'));
      await tester.pumpAndSettle();
      expect(find.text('Destino /profile/recorridos'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      expect(find.byType(ProducerReportsView), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
