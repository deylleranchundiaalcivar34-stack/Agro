import 'package:flutter/material.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:proyecto_agro/core/notifications/push_notifications_service.dart';
import 'package:proyecto_agro/core/behavior/device_permissions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:proyecto_agro/core/behavior/device_features.dart';
import 'package:proyecto_agro/core/constants/app_routes.dart';
import 'package:proyecto_agro/features/products/data/services/product_storage_service.dart';
import 'package:proyecto_agro/features/products/presentation/widgets/product_image_picker.dart';
import 'package:proyecto_agro/features/profile/presentation/widgets/device_permissions_section.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestLocation extends GeolocatorPlatform {
  int openedSettings = 0;
  int permissionRequests = 0;
  int permissionChecks = 0;
  LocationPermission permission = LocationPermission.whileInUse;
  bool gps = true;

  @override
  Future<bool> isLocationServiceEnabled() async => gps;

  @override
  Future<LocationPermission> checkPermission() async {
    permissionChecks++;
    return permission;
  }

  @override
  Future<LocationPermission> requestPermission() async {
    permissionRequests++;
    return LocationPermission.whileInUse;
  }

  @override
  Future<bool> openAppSettings() async {
    openedSettings++;
    return true;
  }
}

class _PhotoPickerSpy extends ProductStorageService {
  final openedSources = <ImageSource>[];

  @override
  Future<XFile?> seleccionarImagen({
    ImageSource source = ImageSource.gallery,
  }) async {
    openedSources.add(source);
    return null;
  }
}

void main() {
  test('FCM requiere autorización y respeta la revocación nativa', () {
    for (final state in DevicePermissionState.values) {
      expect(
        PushNotificationsService.hasSystemAuthorization(
          AuthorizationStatus.authorized,
          state,
        ),
        state == DevicePermissionState.granted ||
            state == DevicePermissionState.unavailable,
      );
      expect(
        PushNotificationsService.hasSystemAuthorization(
          AuthorizationStatus.denied,
          state,
        ),
        isFalse,
      );
      expect(
        PushNotificationsService.hasSystemAuthorization(
          AuthorizationStatus.notDetermined,
          state,
        ),
        isFalse,
      );
    }
    expect(
      PushNotificationsService.hasSystemAuthorization(
        AuthorizationStatus.provisional,
        DevicePermissionState.granted,
      ),
      isTrue,
    );
    expect(
      PushNotificationsService.hasSystemAuthorization(
        AuthorizationStatus.authorized,
        null,
      ),
      isTrue,
    );
  });
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          DevicePermissions.channel,
          (_) async => <String, String>{},
        );
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(DevicePermissions.channel, null);
  });
  testWidgets(
    'distingue GPS apagado, permiso denegado y actualización al regresar',
    (tester) async {
      final semantics = tester.ensureSemantics();
      SharedPreferences.setMockInitialValues({});
      await DeviceFeatures.instance.load();
      final location = _TestLocation()
        ..permission = LocationPermission.denied
        ..gps = false;
      final previous = GeolocatorPlatform.instance;
      GeolocatorPlatform.instance = location;
      addTearDown(() => GeolocatorPlatform.instance = previous);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var state = 'restricted';
      messenger.setMockMethodCallHandler(
        DevicePermissions.channel,
        (_) async => {'location': state},
      );
      addTearDown(
        () =>
            messenger.setMockMethodCallHandler(DevicePermissions.channel, null),
      );
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: DevicePermissionsSection()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Restringido por el dispositivo'), findsOneWidget);
      expect(find.text('GPS apagado · Configurar'), findsOneWidget);
      expect(location.permissionRequests, 0);
      await tester.tap(find.text('Ubicación'));
      await tester.pumpAndSettle();
      expect(location.openedSettings, 1);
      expect(location.permissionRequests, 0);
      state = 'granted';
      location.permission = LocationPermission.whileInUse;
      location.gps = true;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Permitido'), findsOneWidget);
      expect(find.text('GPS apagado · Configurar'), findsNothing);
      expect(location.permissionRequests, 0);
      semantics.dispose();
    },
  );

  test('la ubicación solo se solicita mediante una acción explícita', () async {
    final location = _TestLocation()..permission = LocationPermission.denied;
    final previous = GeolocatorPlatform.instance;
    GeolocatorPlatform.instance = location;
    addTearDown(() => GeolocatorPlatform.instance = previous);
    expect(await DevicePermissions.location(), LocationPermission.denied);
    expect(location.permissionRequests, 0);
    expect(
      await DevicePermissions.location(request: true),
      LocationPermission.whileInUse,
    );
    expect(location.permissionRequests, 1);
    location.permission = LocationPermission.deniedForever;
    expect(
      await DevicePermissions.location(request: true),
      LocationPermission.deniedForever,
    );
    expect(location.permissionRequests, 1);
  });

  testWidgets(
    'Cámara y galería apagadas muestran el aviso en las dos acciones',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'agro_device_feature_camera': false,
      });
      await DeviceFeatures.instance.load();
      final picker = _PhotoPickerSpy();
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => Scaffold(
              body: ProductImagePicker(
                onChanged: (_) {},
                storageService: picker,
              ),
            ),
          ),
          GoRoute(
            path: AppRoutes.profileSecurity,
            builder: (_, _) =>
                const Scaffold(body: Text('Seguridad de prueba')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Seleccionar imagen'));
      await tester.pumpAndSettle();
      expect(
        find.text('Activa Cámara y galería para añadir una foto.'),
        findsOneWidget,
      );
      expect(picker.openedSources, isEmpty);

      await tester.tap(find.byTooltip('Tomar fotografia'));
      await tester.pumpAndSettle();
      expect(
        find.text('Activa Cámara y galería para añadir una foto.'),
        findsOneWidget,
      );
      expect(picker.openedSources, isEmpty);

      await tester.tap(find.text('Abrir permisos'));
      await tester.pumpAndSettle();
      expect(find.text('Seguridad de prueba'), findsOneWidget);
    },
  );

  testWidgets(
    'los interruptores no simulan revocación y conservan la preferencia de fotos',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await DeviceFeatures.instance.load();
      final location = _TestLocation();
      final previous = GeolocatorPlatform.instance;
      GeolocatorPlatform.instance = location;
      addTearDown(() => GeolocatorPlatform.instance = previous);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: DevicePermissionsSection()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      for (final label in ['Ubicación', 'Cámara y galería']) {
        await tester.ensureVisible(find.text(label));
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        final tile = find.widgetWithText(SwitchListTile, label);
        expect(tester.widget<SwitchListTile>(tile).value, label == 'Ubicación');
      }
      expect(location.openedSettings, 1);
      expect(location.permissionRequests, 0);

      final reloaded = DeviceFeatures();
      addTearDown(reloaded.dispose);
      await reloaded.load();
      expect(reloaded.isEnabled(DeviceFeature.location), isTrue);
      expect(reloaded.isEnabled(DeviceFeature.photos), isFalse);
      expect(
        await ProductStorageService().seleccionarImagen(
          source: ImageSource.camera,
        ),
        isNull,
      );

      expect(await ProductStorageService().seleccionarImagen(), isNull);
      expect(await ProductStorageService().seleccionarAvatar(), isNull);

      await tester.ensureVisible(
        find.text('Administrar permisos del dispositivo'),
      );
      await tester.tap(find.text('Administrar permisos del dispositivo'));
      await tester.pumpAndSettle();
      expect(location.openedSettings, 2);
      expect(location.permissionRequests, 0);
    },
  );
  testWidgets('administración comparte estados reales sin solicitar permisos', (
    tester,
  ) async {
    final location = _TestLocation();
    final previous = GeolocatorPlatform.instance;
    GeolocatorPlatform.instance = location;
    addTearDown(() => GeolocatorPlatform.instance = previous);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: DevicePermissionsSection(isAdministrator: true),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Ubicación'), findsOneWidget);
    expect(find.text('Cámara y galería'), findsOneWidget);
    expect(find.text('Foto del perfil'), findsOneWidget);
    expect(location.permissionChecks, greaterThan(0));
    expect(location.permissionRequests, 0);

    await tester.ensureVisible(
      find.text('Administrar permisos del dispositivo'),
    );
    await tester.tap(find.text('Administrar permisos del dispositivo'));
    await tester.pumpAndSettle();
    expect(location.openedSettings, 1);
    expect(location.permissionChecks, greaterThan(0));
    expect(location.permissionRequests, 0);
  });
}
