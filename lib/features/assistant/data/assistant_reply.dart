import '../../../core/constants/app_routes.dart';

bool isAssistantRecordId(Object? value) =>
    value is String &&
    RegExp(r'^[0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$')
        .hasMatch(value);

enum AssistantTargetKind { product, producer, catalogue }

class AssistantTarget {
  const AssistantTarget.product(String id)
    : kind = AssistantTargetKind.product,
      ids = const [],
      recordId = id,
      own = false;
  const AssistantTarget.producer(String id)
    : kind = AssistantTargetKind.producer,
      ids = const [],
      recordId = id,
      own = false;
  const AssistantTarget.catalogue(this.ids, {this.own = false})
    : kind = AssistantTargetKind.catalogue,
      recordId = null;
  final AssistantTargetKind kind;
  final List<String> ids;
  final String? recordId;
  final bool own;

  String location(List<String> allowedIds) => switch (kind) {
    AssistantTargetKind.product => AppRoutes.productDetail.replaceFirst(
      ':id',
      allowedIds.single,
    ),
    AssistantTargetKind.producer =>
      AppRoutes.publicProducerProfile.replaceFirst(
        ':producerId',
        allowedIds.single,
      ),
    AssistantTargetKind.catalogue => Uri(
      path: AppRoutes.products,
      queryParameters: {
        'results': allowedIds.join(','),
        if (own) 'mine': 'true',
      },
    ).toString(),
  };
}

class AssistantProductResult {
  const AssistantProductResult({
    required this.id,
    required this.producerId,
    required this.name,
    required this.published,
    this.price,
    this.unit,
    this.category,
    this.phase,
    this.producerName,
    this.place,
    this.distanceKm,
  });
  final String id, producerId, name;
  final bool published;
  final double? price;
  final double? distanceKm;
  final String? unit, category, phase, producerName, place;
  AssistantTarget get productTarget => AssistantTarget.product(id);
  AssistantTarget? get producerTarget =>
      producerName == null ? null : AssistantTarget.producer(producerId);

  static AssistantProductResult? parse(
    Object? value, {
    required String owner,
    required String role,
    required bool own,
  }) {
    if (value is! Map ||
        !isAssistantRecordId(value['id']) ||
        !isAssistantRecordId(value['producerId']))
      return null;
    if (own && (role != 'producer' || value['producerId'] != owner))
      return null;
    if (!own && value['published'] != true) return null;
    String? text(Object? value) =>
        value is String && value.trim().isNotEmpty && value.length <= 120
        ? value.trim()
        : null;
    final name = text(value['name']);
    if (name == null) return null;
    final producer = value['producer'];
    final publicProducer =
        producer is Map &&
        producer['id'] == value['producerId'] &&
        text(producer['name']) != null;
    final price = value['price'];
    return AssistantProductResult(
      id: value['id'] as String,
      producerId: value['producerId'] as String,
      name: name,
      published: value['published'] == true,
      distanceKm:
          value['distanceKm'] is num &&
              (value['distanceKm'] as num).isFinite &&
              (value['distanceKm'] as num) >= 0 &&
              (value['distanceKm'] as num) <= 25
          ? (value['distanceKm'] as num).toDouble()
          : null,
      price: price is num && price.isFinite && price >= 0
          ? price.toDouble()
          : null,
      unit: const ['kg', 'lb', 'unidad'].contains(value['unit'])
          ? value['unit'] as String
          : null,
      category: text(value['category']),
      phase: text(value['phase']),
      producerName: publicProducer ? text(producer['name']) : null,
      place: publicProducer ? text(producer['place']) : null,
    );
  }
}

class AssistantReply {
  const AssistantReply(this.text, {this.products = const [], this.own = false});
  final String text;
  final List<AssistantProductResult> products;
  final bool own;
  AssistantTarget get catalogueTarget => AssistantTarget.catalogue(
    products.map((product) => product.id).toList(),
    own: own,
  );

  factory AssistantReply.fromMap(
    Map<String, dynamic> data, {
    required String owner,
    required String role,
  }) {
    final answer = data['answer'];
    if (answer is! String || answer.trim().isEmpty || answer.length > 6000)
      throw StateError('No se obtuvo una respuesta válida.');
    final navigation = data['navigation'];
    final own = navigation is Map && navigation['own'] == true;
    final rows = navigation is Map ? navigation['products'] : null;
    final products = <String, AssistantProductResult>{};
    if (rows is List)
      for (final row in rows.take(8)) {
        final product = AssistantProductResult.parse(
          row,
          owner: owner,
          role: role,
          own: own,
        );
        if (product != null) products[product.id] = product;
      }
    return AssistantReply(
      answer.trim(),
      products: List.unmodifiable(products.values),
      own: own,
    );
  }
}
