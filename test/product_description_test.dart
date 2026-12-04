import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/features/products/data/models/agricultural_product.dart';
import 'package:proyecto_agro/features/products/data/models/product_model.dart';

void main() {
  test('lectura histórica y copias de fases conservan descripción UTF-8', () {
    final row = <String, dynamic>{
      'id_producto': '1',
      'id_productor': 'p',
      'id_categoria': 1,
      'id_fase_actual': 1,
      'nombre_producto': 'Piña',
      'cantidad_disponible': 2,
      'precio_unitario': 3,
      'estado_publicacion': true,
    };
    expect(AgriculturalProduct.fromMap(row).description, isNull);
    row['descripcion'] = 'Cosecha de mañana';
    final p = AgriculturalProduct.fromMap(row);
    expect(p.withVisibility(false).description, p.description);
    expect(p.withQuantity(1).description, p.description);
    expect(
      p.withDirectSale(phaseId: 2, quantity: 1, price: 2).description,
      p.description,
    );
    expect(
      p.withAlternativeChannels(phaseId: 3, quantity: 1, price: 2).description,
      p.description,
    );
    expect(p.withOrganic(phaseId: 4).description, p.description);
  });
  test('serialización conserva o elimina la descripción explícitamente', () {
    final product = ProductModel(
      idProductor: 'p',
      idCategoria: 1,
      idFaseActual: 1,
      nombreProducto: 'Piña',
      cantidadDisponible: 1,
      precioUnitario: 2,
      descripcion: 'Árbol',
    );
    expect(
      product.copyWith(nombreProducto: 'Uva').toJson()['descripcion'],
      'Árbol',
    );
    expect(
      product.copyWith(clearDescripcion: true).toJson()['descripcion'],
      isNull,
    );
  });
}
