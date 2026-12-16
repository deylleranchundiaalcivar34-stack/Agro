import 'dart:async';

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
  final events = StreamController<void>.broadcast();

  @override
  Stream<void> changes(String account) => events.stream;

  @override
  Future<ContactRequest?> readProductContact({
    required String account,
    required String productId,
  }) async => null;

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
  testWidgets(
    'cerrar la consulta con el campo activo no usa controladores dispuestos',
    (tester) async {
      final repository = _Requests();
      addTearDown(repository.events.close);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ContactProducerButton(
              account: 'buyer',
              productId: product.id,
              product: product,
              repository: repository,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Consultar al productor'));
      await tester.pumpAndSettle();
      await tester.showKeyboard(find.byType(TextFormField).first);
      await tester.pump();
      await tester.tapAt(const Offset(8, 8));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}
