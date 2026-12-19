import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:proyecto_agro/core/behavior/device_permissions.dart';
import 'package:proyecto_agro/features/profile/presentation/widgets/device_permissions_section.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Location extends GeolocatorPlatform {
  int opened = 0;
  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.whileInUse;
  @override
  Future<bool> isLocationServiceEnabled() async => true;
  @override
  Future<bool> openAppSettings() async {
    opened++;
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  var state = 'pending';
  var requests = 0;
  late GeolocatorPlatform previous;
  late _Location location;
  setUp(() {
    previous = GeolocatorPlatform.instance;
    GeolocatorPlatform.instance = location = _Location();
    SharedPreferences.setMockInitialValues({});
    state = 'pending';
    requests = 0;
    messenger.setMockMethodCallHandler(DevicePermissions.channel, (call) async {
      if (call.method == 'requestMicrophone') {
        requests++;
        return state = 'granted';
      }
      return {'microphone': state};
    });
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugin.csdcorp.com/speech_to_text'),
      (_) async => fail('No debe activar el reconocedor desde Seguridad'),
    );
  });
  tearDown(() {
    GeolocatorPlatform.instance = previous;
    messenger.setMockMethodCallHandler(DevicePermissions.channel, null);
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugin.csdcorp.com/speech_to_text'),
      null,
    );
  });
  Future<void> show(WidgetTester tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: DevicePermissionsSection()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Micrófono'));
  }

  SwitchListTile tile(WidgetTester tester) => tester.widget<SwitchListTile>(
    find.widgetWithText(SwitchListTile, 'Micrófono'),
  );
  testWidgets(
    'solicita solo por acción explícita, sin preferencia ficticia ni captura',
    (tester) async {
      await show(tester);
      expect(requests, 0);
      expect(tile(tester).value, isFalse);
      expect(find.text('Dictado y asistente por voz'), findsOneWidget);
      await tester.tap(find.text('Micrófono'));
      await tester.pumpAndSettle();
      expect(requests, 1);
      expect(tile(tester).value, isTrue);
      expect(
        (await SharedPreferences.getInstance()).get(
          'agro_device_feature_microphone',
        ),
        isNull,
      );
    },
  );
  for (final blocked in ['permanentlyDenied', 'restricted']) {
    testWidgets(
      '$blocked explica y actualiza al volver de ajustes sin escuchar',
      (tester) async {
        state = blocked;
        await show(tester);
        await tester.tap(find.text('Micrófono'));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(requests, 0);
        await tester.tap(find.text('Abrir ajustes'));
        await tester.pumpAndSettle();
        expect(location.opened, 1);
        state = 'granted';
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();
        expect(tile(tester).value, isTrue);
        expect(requests, 0);
        state = 'denied';
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();
        expect(tile(tester).value, isFalse);
      },
    );
  }
}
