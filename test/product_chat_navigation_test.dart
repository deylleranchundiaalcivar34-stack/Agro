import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/features/chat/data/models/contact_request.dart';
import 'package:proyecto_agro/features/chat/data/repositories/contact_requests_repository.dart';
import 'package:proyecto_agro/features/chat/presentation/widgets/contact_producer_button.dart';
import 'package:proyecto_agro/features/products/data/models/agricultural_product.dart';

// La solicitud guarda el producto y la cantidad sin abrir el chat directamente.
class _Requests extends ContactRequestsRepository {
  _Requests() : super(supabaseService: SupabaseService());
  String? productId;
  double? quantity;
  @override
  Future<ContactRequest> create({
    required String productId,
    required double quantity,
    required String initialMessage,
  }) async {
    this.productId = productId;
    this.quantity = quantity;
    return ContactRequest(
      id: 'request',
      productId: productId,
      buyerId: 'buyer',
      productName: 'Moras',
      buyerName: 'Buyer',
      productUnit: null,
      quantity: quantity,
      initialMessage: initialMessage,
      status: 'pendiente',
      createdAt: null,
    );
  }

  @override
  Future<ContactRequest> createWithRetry({
    required String productId,
    required double quantity,
    required String initialMessage,
  }) => create(
    productId: productId,
    quantity: quantity,
    initialMessage: initialMessage,
  );
}

const product = AgriculturalProduct(
  id: 'product-1',
  producerId: 'producer-1',
  categoryId: 1,
  phaseId: 1,
  name: 'Moras',
  availableQuantity: 50,
  unitPrice: 2,
  isPublished: true,
  categoryName: 'Frutas',
  phaseName: 'Preventa',
);

void main() {
  testWidgets('la consulta se envia antes de abrir un chat', (tester) async {
    final repository = _Requests();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ContactProducerButton(product: product, repository: repository),
        ),
      ),
    );
    await tester.tap(find.text('Consultar al productor'));
    await tester.pumpAndSettle();
    expect(repository.productId, isNull);
    await tester.enterText(find.byType(TextFormField).first, '3');
    await tester.ensureVisible(find.text('Enviar consulta'));
    await tester.tap(find.text('Enviar consulta'));
    await tester.pumpAndSettle();
    expect(repository.productId, 'product-1');
    expect(repository.quantity, 3);
    expect(find.textContaining('Consulta enviada'), findsOneWidget);
  });
}
