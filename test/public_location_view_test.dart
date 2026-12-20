import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:proyecto_agro/features/map/presentation/widgets/map_point_picker.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/features/map/data/models/public_producer_location.dart';
import 'package:proyecto_agro/features/map/data/repositories/public_location_repository.dart';
import 'package:proyecto_agro/features/map/presentation/views/public_location_edit_view.dart';

class _FakeLocationRepository extends PublicLocationRepository {
  _FakeLocationRepository() : super(supabaseService: SupabaseService());
  int saves = 0;
  @override
  Future<PublicProducerLocation?> getMine() async => null;
  @override
  Future<PublicProducerLocation> saveMine({
    required String alias,
    required String placeName,
    required double latitude,
    required double longitude,
  }) async {
    saves++;
    return PublicProducerLocation.manual(
      producerId: 'p',
      alias: alias,
      placeName: placeName,
      latitude: latitude,
      longitude: longitude,
    );
  }

  @override
  Future<void> removeMine() async {}
}

void main() {
  testWidgets('punto bloquea geografía; quitar limpia y no permite guardar', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PublicLocationEditView(
          repository: _FakeLocationRepository(),
          showTiles: false,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Comercio QA');
    final picker = tester.widget<MapPointPicker>(find.byType(MapPointPicker));
    await tester.runAsync(() async {
      await (picker.onSelect as dynamic)(const LatLng(-1.67, -78.65));
    });
    await tester.pumpAndSettle();
    expect(
      tester.widget<MapPointPicker>(find.byType(MapPointPicker)).readOnly,
      isTrue,
    );
    final geographic = tester
        .widgetList<TextField>(find.byType(TextField))
        .skip(1);
    expect(geographic.every((field) => field.readOnly), isTrue);
    expect(find.text('Chimborazo'), findsOneWidget);
    expect(find.text('Riobamba'), findsOneWidget);
    await tester.ensureVisible(find.text('Cambiar ubicación'));
    await tester.tap(find.text('Cambiar ubicación'));
    await tester.pump();
    await tester.ensureVisible(find.text('Quitar marcador'));
    await tester.tap(find.text('Quitar marcador'));
    await tester.pump();
    expect(
      tester.widget<MapPointPicker>(find.byType(MapPointPicker)).selectedPoint,
      isNull,
    );
    expect(find.text('Chimborazo'), findsNothing);
    expect(find.text('Riobamba'), findsNothing);
    expect(
      tester
          .widget<ElevatedButton>(
            find.widgetWithText(ElevatedButton, 'Guardar ubicación'),
          )
          .onPressed,
      isNull,
    );
  });
}
