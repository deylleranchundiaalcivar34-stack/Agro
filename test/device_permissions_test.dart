import 'package:flutter/material.dart';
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

  @override
  Future<LocationPermission> checkPermission() async {
    permissionChecks++;
    return LocationPermission.whileInUse;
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
    'las viñetas guardan cambios sin abrir ajustes ni pedir permisos',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await DeviceFeatures.instance.load();
      final location = _TestLocation();
      final previous = GeolocatorPlatform.instance;
      GeolocatorPlatform.instance = location;
      addTearDown(() => GeolocatorPlatform.instance = previous);

      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: DevicePermissionsSection())),
      );
      await tester.pumpAndSettle();

      for (final label in ['Ubicación', 'Cámara y galería']) {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        final tile = find.widgetWithText(SwitchListTile, label);
        expect(tester.widget<SwitchListTile>(tile).value, isFalse);
      }
      expect(location.openedSettings, 0);
      expect(location.permissionRequests, 0);

      final reloaded = DeviceFeatures();
      addTearDown(reloaded.dispose);
      await reloaded.load();
      expect(reloaded.isEnabled(DeviceFeature.location), isFalse);
      expect(reloaded.isEnabled(DeviceFeature.photos), isFalse);
      expect(
        await ProductStorageService().seleccionarImagen(
          source: ImageSource.camera,
        ),
        isNull,
      );

      expect(await ProductStorageService().seleccionarImagen(), isNull);
      expect(await ProductStorageService().seleccionarAvatar(), isNull);

      await tester.tap(find.text('Abrir ajustes del teléfono'));
      await tester.pumpAndSettle();
      expect(location.openedSettings, 1);
      expect(location.permissionRequests, 0);
    },
  );
  testWidgets(
    'los permisos administrativos conservan fotos y ajustes sin consultar GPS',
    (tester) async {
      final location = _TestLocation();
      final previous = GeolocatorPlatform.instance;
      GeolocatorPlatform.instance = location;
      addTearDown(() => GeolocatorPlatform.instance = previous);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: DevicePermissionsSection(isAdministrator: true)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Ubicación'), findsNothing);
      expect(find.text('Cámara y galería'), findsOneWidget);
      expect(
        find.text('Elige una foto para tu perfil administrativo.'),
        findsOneWidget,
      );
      expect(location.permissionChecks, 0);
      expect(location.permissionRequests, 0);

      await tester.tap(find.text('Abrir ajustes del teléfono'));
      await tester.pumpAndSettle();
      expect(location.openedSettings, 1);
      expect(location.permissionChecks, 0);
      expect(location.permissionRequests, 0);
    },
  );
}
