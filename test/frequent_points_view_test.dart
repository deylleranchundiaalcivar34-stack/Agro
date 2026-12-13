import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:proyecto_agro/core/constants/app_routes.dart';
import 'package:proyecto_agro/core/widgets/agro_select_field.dart';
import 'package:proyecto_agro/features/map/data/models/ecuador_administrative_catalog.dart';
import 'package:proyecto_agro/features/map/data/services/administrative_area_resolver.dart';
import 'package:proyecto_agro/core/router/app_router.dart';
import 'package:proyecto_agro/features/auth/presentation/viewmodels/auth_viewmodel.dart';
import 'package:proyecto_agro/features/producer_routes/data/models/frequent_point.dart';
import 'package:proyecto_agro/features/producer_routes/data/repositories/frequent_points_repository.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/views/frequent_points_view.dart';
import 'package:proyecto_agro/features/map/presentation/widgets/map_point_picker.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/widgets/frequent_point_location.dart';

class _MemoryPoints extends FrequentPointsRepository {
  int saves = 0;
  bool metadata = true;
  @override
  Future<bool> supportsDetails() async => metadata;
  final points = <FrequentPoint>[];
  bool blocksDelete = false;

  @override
  Future<List<FrequentPoint>> listMine() async => List.of(points);

  @override
  Future<FrequentPoint> save({
    String? id,
    required String name,
    required LatLng coordinates,
    FrequentPointDetails? details,
  }) async {
    saves++;
    final point = FrequentPoint(
      id: id ?? 'p1',
      name: name,
      coordinates: coordinates,
      details: details ?? const FrequentPointDetails(),
    );
    points.removeWhere((old) => old.id == point.id);
    points.add(point);
    return point;
  }

  @override
  Future<void> remove(String id) async {
    if (blocksDelete) throw const FrequentPointInUse();
    points.removeWhere((point) => point.id == id);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await EcuadorAdministrativeCatalog.load();
    await AdministrativeAreaResolver().resolve(
      latitude: -1.67,
      longitude: -78.65,
    );
  });
  testWidgets(
    'búsqueda compacta, consulta inmutable, centrado y edición explícita',
    (tester) async {
      const point = FrequentPoint(
        id: 'market',
        name: 'Mercado norte',
        coordinates: LatLng(-1.67, -78.65),
        details: FrequentPointDetails(
          type: 'mercado',
          reference: 'Entrada junto al parque',
          visitMinutes: 15,
        ),
      );
      final repo = _MemoryPoints()..points.add(point);
      await tester.pumpWidget(
        MaterialApp(
          home: FrequentPointsView(repository: repo, showTiles: false),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Sin coincidencias');
      await tester.pumpAndSettle();
      expect(find.text('Mercado norte'), findsNothing);
      await tester.tap(find.byTooltip('Limpiar búsqueda'));
      tester.testTextInput.hide();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mercado norte'));
      await tester.pumpAndSettle();
      expect(find.text('Ubicación guardada'), findsOneWidget);
      expect(find.text('Entrada junto al parque'), findsOneWidget);
      expect(find.byType(TextFormField), findsNothing);
      expect(find.text('Guardar punto'), findsNothing);
      final picker = tester.widget<MapPointPicker>(find.byType(MapPointPicker));
      expect(picker.readOnly, isTrue);
      expect(
        tester.widget<FlutterMap>(find.byType(FlutterMap)).options.onTap,
        isNull,
      );
      await tester.drag(find.byType(FlutterMap), const Offset(70, 20));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Centrar punto guardado'));
      await tester.pumpAndSettle();
      expect(
        picker.controller.camera.center.latitude,
        closeTo(point.coordinates.latitude, .00001),
      );
      expect(
        picker.controller.camera.center.longitude,
        closeTo(point.coordinates.longitude, .00001),
      );
      expect(repo.saves, 0);
      await tester.tap(find.byTooltip('Editar punto'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await Future<void>.delayed(Duration.zero);
      });
      await tester.pumpAndSettle();
      expect(find.text('Editar punto'), findsOneWidget);
      expect(
        tester.widget<MapPointPicker>(find.byType(MapPointPicker)).readOnly,
        isFalse,
      );
      await tester.enterText(
        find.byType(TextFormField).first,
        'Mercado actualizado',
      );
      tester.testTextInput.hide();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guardar punto'));
      await tester.pumpAndSettle();
      expect(repo.saves, 1);
      expect(repo.points.single.name, 'Mercado actualizado');
      expect(repo.points.single.coordinates, point.coordinates);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'GPS y selección manual actualizan provincia y cantón sin consultas externas',
    (tester) async {
      var fixes = 0;
      const channel = MethodChannel('flutter.baseflow.com/geolocator');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        switch (call.method) {
          case 'isLocationServiceEnabled':
            return true;
          case 'checkPermission':
            return 2;
          case 'getCurrentPosition':
            fixes++;
            return {
              'latitude': -1.67,
              'longitude': -78.65,
              'timestamp': DateTime.now().millisecondsSinceEpoch,
              'accuracy': 5.0,
              'altitude': 0.0,
              'altitude_accuracy': 0.0,
              'heading': 0.0,
              'heading_accuracy': 0.0,
              'speed': 0.0,
              'speed_accuracy': 0.0,
            };
        }
        throw StateError('Consulta inesperada: ${call.method}');
      });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        ),
      );
      final repo = _MemoryPoints();
      await tester.pumpWidget(
        MaterialApp(
          home: FrequentPointsView(repository: repo, showTiles: false),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Agregar punto'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField).first,
        'Lugar de visita',
      );
      tester.testTextInput.hide();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Usar mi ubicación'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await Future<void>.delayed(Duration.zero);
      });
      await tester.pumpAndSettle();
      expect(fixes, 1);
      expect(find.textContaining('Riobamba'), findsOneWidget);
      const quito = LatLng(-0.18, -78.467);
      tester.widget<FlutterMap>(find.byType(FlutterMap)).options.onTap!(
        const TapPosition(Offset.zero, Offset.zero),
        quito,
      );
      await tester.runAsync(() async {
        await Future<void>.delayed(Duration.zero);
      });
      await tester.pumpAndSettle();
      expect(find.textContaining('Pichincha'), findsOneWidget);
      expect(find.textContaining('Riobamba'), findsNothing);
      await tester.tap(find.text('Guardar punto'));
      await tester.pumpAndSettle();
      expect(repo.points.single.coordinates, quito);
      expect(repo.points.single.details.provinceCode, 'EC17');
      expect(repo.points.single.details.cantonCode, 'EC1701');
      expect(fixes, 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Guardar permanece pulsable con teclado y texto ampliado; mapa visible al consultar',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(2),
              viewInsets: const EdgeInsets.only(bottom: 260),
              disableAnimations: true,
            ),
            child: child!,
          ),
          home: FrequentPointsView(
            repository: _MemoryPoints(),
            showTiles: false,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Agregar punto'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField).first,
        'Lugar de visita',
      );
      await tester.pumpAndSettle();
      expect(find.text('Guardar punto').hitTestable(), findsOneWidget);
      await tester.ensureVisible(find.text('Referencia y duración'));
      await tester.pumpAndSettle();
      expect(find.text('Guardar punto').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(2),
              disableAnimations: true,
            ),
            child: child!,
          ),
          home: FrequentPointLocation(
            point: FrequentPoint(
              id: 'long',
              name: 'Mercado de productores de la zona norte',
              coordinates: const LatLng(-1.67, -78.65),
              details: FrequentPointDetails(
                type: 'mercado',
                reference: List.filled(
                  12,
                  'Entrada junto al mercado.',
                ).join(' '),
                visitMinutes: 30,
              ),
            ),
            showTiles: false,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(FlutterMap)).height, greaterThan(250));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  test('recorridos y su subpágina requieren el rol productor', () {
    for (final path in [
      AppRoutes.producerRoutes,
      AppRoutes.frequentPoints,
      AppRoutes.journeyPlanner,
      AppRoutes.newFrequentPoint,
    ]) {
      final uri = Uri.parse(path);
      expect(AppRouter.roleRedirect(UserRole.producer, uri), isNull);
      expect(AppRouter.roleRedirect(UserRole.buyer, uri), AppRoutes.products);
      expect(AppRouter.roleRedirect(UserRole.admin, uri), AppRoutes.adminHome);
    }
  });

  testWidgets('elige coordenadas y gestiona puntos privados', (tester) async {
    final repo = _MemoryPoints();
    await tester.pumpWidget(
      MaterialApp(home: FrequentPointsView(repository: repo, showTiles: false)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Todavía no tienes puntos guardados.'), findsOneWidget);
    await tester.tap(find.text('Agregar punto'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Finca');
    await tester.tap(find.text('Guardar punto'));
    await tester.pumpAndSettle();
    expect(find.text('Selecciona un punto en el mapa.'), findsOneWidget);
    expect(repo.points, isEmpty);

    tester.widget<FlutterMap>(find.byType(FlutterMap)).options.onTap!(
      const TapPosition(Offset.zero, Offset.zero),
      const LatLng(-1.54321, -78.12345),
    );
    await tester.runAsync(() async {
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byType(AgroSelectField<String>).first);
    await tester.tap(find.byType(AgroSelectField<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tienda').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Referencia y duración'));
    await tester.tap(find.text('Referencia y duración'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byType(TextFormField).at(1));
    await tester.enterText(
      find.byType(TextFormField).at(1),
      'Frente al parque',
    );
    await tester.ensureVisible(find.text('15 min'));
    await tester.tap(find.text('15 min'));
    tester.testTextInput.hide();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar punto'));
    await tester.pumpAndSettle();
    expect(find.text('Finca'), findsOneWidget);
    expect(repo.points.single.coordinates, const LatLng(-1.54321, -78.12345));
    expect(repo.points.single.details.type, 'tienda');
    expect(repo.points.single.details.visitMinutes, 15);
    expect(find.text('Frente al parque'), findsNothing);
    await tester.tap(find.text('Finca'));
    await tester.pumpAndSettle();
    expect(find.text('Frente al parque'), findsOneWidget);
    expect(
      tester.widget<MapPointPicker>(find.byType(MapPointPicker)).readOnly,
      isTrue,
    );
    expect(
      tester.widget<FlutterMap>(find.byType(FlutterMap)).options.initialCenter,
      repo.points.single.coordinates,
    );
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.byType(PopupMenuButton<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Editar punto'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Mercado');
    await tester.tap(find.text('Guardar punto'));
    await tester.pumpAndSettle();
    expect(find.text('Mercado'), findsOneWidget);
    expect(repo.points, hasLength(1));

    repo.blocksDelete = true;
    await tester.tap(find.byType(PopupMenuButton<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eliminar punto'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eliminar'));
    await tester.pumpAndSettle();
    expect(find.textContaining('se usa en un recorrido'), findsOneWidget);
    expect(find.text('Mercado'), findsOneWidget);

    repo.blocksDelete = false;
    await tester.tap(find.byType(PopupMenuButton<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eliminar punto'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eliminar'));
    await tester.pumpAndSettle();
    expect(repo.points, isEmpty);
    expect(find.text('Todavía no tienes puntos guardados.'), findsOneWidget);
  });

  testWidgets(
    'punto sin guardar conserva cambios con ambos botones de regreso',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: FrequentPointsView(
            repository: _MemoryPoints(),
            showTiles: false,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Agregar punto'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, 'Lugar privado');
      tester.testTextInput.hide();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('¿Descartar cambios?'), findsOneWidget);
      await tester.tap(find.text('Seguir editando'));
      await tester.pumpAndSettle();
      expect(find.text('Lugar privado'), findsOneWidget);
      await tester.tap(find.byTooltip('Volver'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Descartar'));
      await tester.pumpAndSettle();
      expect(find.text('Todavía no tienes puntos guardados.'), findsOneWidget);
    },
  );

  testWidgets(
    'sin migración no descarta silenciosamente los campos ampliados',
    (tester) async {
      final repo = _MemoryPoints()..metadata = false;
      await tester.pumpWidget(
        MaterialApp(
          home: FrequentPointsView(repository: repo, showTiles: false),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Agregar punto'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await Future<void>.delayed(Duration.zero);
      });
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, 'Prueba');
      tester.widget<FlutterMap>(find.byType(FlutterMap)).options.onTap!(
        const TapPosition(Offset.zero, Offset.zero),
        const LatLng(-1.67, -78.65),
      );
      await tester.runAsync(() async {
        await Future<void>.delayed(Duration.zero);
      });
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Referencia y duración'));
      await tester.tap(find.text('Referencia y duración'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byType(TextFormField).at(1));
      await tester.enterText(
        find.byType(TextFormField).at(1),
        'Referencia que no se puede guardar todavía',
      );
      tester.testTextInput.hide();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guardar punto'));
      await tester.pumpAndSettle();
      expect(repo.points, isEmpty);
      // El error se desplaza a la vista; Guardar permanece en el área fija.
      expect(
        find.textContaining('requieren la migración pendiente'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
