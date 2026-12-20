import 'package:latlong2/latlong.dart';

import 'public_producer_location.dart';
import '../../../products/data/models/agricultural_product.dart';

/// Agrupa los datos de un productor para el mapa.
class ProducerMapEntry {
  const ProducerMapEntry(this.location, this.products);
  final PublicProducerLocation location;
  final List<AgriculturalProduct> products;

  static List<ProducerMapEntry> fromData(
    List<PublicProducerLocation> locations,
    List<AgriculturalProduct> products,
  ) {
    final productsByProducer = <String, List<AgriculturalProduct>>{};
    for (final product in products) {
      // El mapa comercial muestra solo oferta disponible fuera de la fase orgánica.
      if (!product.isPublished ||
          product.isOrganic ||
          product.availableQuantity <= 0) {
        continue;
      }
      (productsByProducer[product.producerId] ??= []).add(product);
    }

    return locations
        .map((location) {
          return ProducerMapEntry(
            location,
            productsByProducer[location.producerId] ?? const [],
          );
        })
        .where((entry) => entry.products.isNotEmpty)
        .toList(growable: false);
  }

  static List<ProducerMapEntry> withinRadius(
    List<ProducerMapEntry> entries,
    LatLng? position,
    double radiusKm,
  ) {
    if (position == null) {
      return entries;
    }
    return entries
        .where(
          (entry) =>
              const Distance().as(
                LengthUnit.Kilometer,
                position,
                LatLng(entry.location.latitude, entry.location.longitude),
              ) <=
              radiusKm,
        )
        .toList();
  }
}
