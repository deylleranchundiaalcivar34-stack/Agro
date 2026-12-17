import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:proyecto_agro/features/products/data/models/agricultural_product.dart';
import 'package:proyecto_agro/features/products/data/models/product_unit.dart';
import 'package:proyecto_agro/features/products/presentation/widgets/product_share_button.dart';
import 'package:proyecto_agro/features/products/presentation/widgets/product_photo_gallery.dart';

void main() {
  const product = AgriculturalProduct(
    id: 'private-product-id',
    producerId: 'private-owner-id',
    categoryId: 1,
    phaseId: 2,
    name: 'Piña & limón',
    availableQuantity: 98765,
    unitPrice: 2.5,
    unit: ProductUnit.kg,
    isPublished: true,
    categoryName: 'Frutas',
    phaseName: 'Venta directa',
    description: 'Texto no incluido en el mensaje compartido',
  );

  test('WhatsApp codifica datos públicos sin inventario privado ni identificadores', () {
    final uri = productWhatsAppUri(product)!;
    expect(uri.scheme, 'https');
    expect(uri.host, 'wa.me');
    final text = uri.queryParameters['text']!;
    expect(text, contains('Piña & limón'));
    expect(text, contains(product.priceWithUnit));
    for (final private in [
      product.id,
      product.producerId,
      '98765',
      product.description!,
    ]) {
      expect(text, isNot(contains(private)));
    }
  });

  testWidgets('galería adapta su altura y actualiza el contador al deslizar', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(640, 360);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ProductPhotoGallery(
            images: ['https://example.com/a.jpg', 'https://example.com/b.jpg'],
          ),
        ),
      ),
    );
    expect(
      tester.getSize(find.byType(ProductPhotoGallery)).height,
      lessThanOrEqualTo(162),
    );
    expect(find.text('1 / 2'), findsOneWidget);
    await tester.drag(find.byType(PageView), const Offset(-600, 0));
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: ProductPhotoGallery(images: [])),
      ),
    );
    expect(find.text('2 / 2'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test(
    'no permite compartir publicaciones ocultas ni aprovechamiento orgánico',
    () {
      expect(productWhatsAppUri(product.withVisibility(false)), isNull);
      expect(productWhatsAppUri(product.withOrganic(phaseId: 4)), isNull);
    },
  );
}
