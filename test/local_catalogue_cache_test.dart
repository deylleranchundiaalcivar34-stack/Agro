import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:proyecto_agro/features/products/data/services/local_catalogue_cache.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'conserva catálogo consultado sin mezclar cuentas ni inventar resultados',
    () async {
      SharedPreferences.setMockInitialValues({});
      const rows = [
        {'nombre': 'Banano', 'id_categoria': 18, 'nombre_categoria': 'Frutas'},
      ];
      await LocalCatalogueCache.save('uno', 'name:banano', rows);
      expect(await LocalCatalogueCache.read('uno', 'name:banano'), rows);
      expect(await LocalCatalogueCache.read('dos', 'name:banano'), isEmpty);
      expect(await LocalCatalogueCache.read('uno', 'name:tractor'), isEmpty);
    },
  );
}
