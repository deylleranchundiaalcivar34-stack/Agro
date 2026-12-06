typedef AdminStatisticsLoader = Future<AdminStatistics> Function(
  AdminReportRange range,
);

enum AdminStatisticsFailure { unavailable, forbidden }

/// Dates represent calendar days in continental Ecuador (UTC−05:00).
class AdminReportRange {
  AdminReportRange(DateTime start, DateTime end)
    : start = DateTime.utc(start.year, start.month, start.day),
      end = DateTime.utc(end.year, end.month, end.day);

  factory AdminReportRange.recent(int days, {DateTime? now}) {
    final today = ecuadorTime(now ?? DateTime.now());
    return AdminReportRange(today.subtract(Duration(days: days - 1)), today);
  }

  static DateTime ecuadorTime(DateTime value) =>
      value.toUtc().subtract(const Duration(hours: 5));

  static String isoDate(DateTime date) =>
      date.toIso8601String().split('T').first;

  final DateTime start;
  final DateTime end;

  int get days => end.difference(start).inDays + 1;

  String get label => '${isoDate(start)} a ${isoDate(end)}';
}

class AdminCount {
  const AdminCount(this.label, this.total);
  final String label;
  final int total;
}

class AdminDailyStatistics {
  AdminDailyStatistics.fromMap(Map<String, dynamic> map)
    : date = DateTime.parse(map['fecha'] as String),
      users = _count(map, 'usuarios'),
      producers = _count(map, 'productores'),
      buyers = _count(map, 'compradores'),
      admins = _count(map, 'administradores'),
      listings = _count(map, 'publicaciones'),
      visible = _count(map, 'visibles'),
      available = _count(map, 'disponibles');

  final DateTime date;
  final int users;
  final int producers;
  final int buyers;
  final int admins;
  final int listings;
  final int visible;
  final int available;
}

class AdminProvinceStatistics {
  AdminProvinceStatistics.fromMap(Map<String, dynamic> map)
    : name = map['nombre'] as String,
      producers = _count(map, 'productores'),
      listings = _count(map, 'publicaciones');

  final String name;
  final int producers;
  final int listings;
}

class AdminReferenceStatistics {
  AdminReferenceStatistics.fromMap(Map<String, dynamic> map)
    : category = map['categoria'] as String,
      status = map['estado'] as String,
      references = _count(map, 'referencias'),
      synonyms = _count(map, 'sinonimos');

  final String category;
  final String status;
  final int references;
  final int synonyms;
}

class AdminStatistics {
  AdminStatistics.fromMap(Map<String, dynamic> map)
    : totals = Map<String, int>.from(map['totales'] as Map),
      previous = Map<String, int>.from(map['periodo_previo'] as Map),
      daily = _rows(map, 'dias').map(AdminDailyStatistics.fromMap).toList(),
      phases = _counts(map, 'fases'),
      categories = _counts(map, 'categorias'),
      products = _counts(map, 'productos'),
      provinces = _rows(
        map,
        'provincias',
      ).map(AdminProvinceStatistics.fromMap).toList(),
      references = _rows(
        map,
        'referencias',
      ).map(AdminReferenceStatistics.fromMap).toList();

  final Map<String, int> totals;
  final Map<String, int> previous;
  final List<AdminDailyStatistics> daily;
  final List<AdminCount> phases;
  final List<AdminCount> categories;
  final List<AdminCount> products;
  final List<AdminProvinceStatistics> provinces;
  final List<AdminReferenceStatistics> references;

  int get periodUsers => daily.fold(0, (total, day) => total + day.users);
  int get periodListings => daily.fold(0, (total, day) => total + day.listings);

  int total(String key) => totals[key]!;
  int previousTotal(String key) => previous[key]!;

  static List<AdminCount> _counts(Map<String, dynamic> map, String key) =>
      _rows(map, key)
          .map(
            (row) => AdminCount(row['nombre'] as String, _count(row, 'total')),
          )
          .toList(growable: false);
}

int _count(Map<String, dynamic> map, String key) => map[key] as int;

Iterable<Map<String, dynamic>> _rows(Map<String, dynamic> map, String key) =>
    (map[key] as List).map((row) => Map<String, dynamic>.from(row as Map));

class AdminReport {
  const AdminReport({
    required this.title,
    required this.headers,
    required this.rows,
    this.scope,
  });

  final String title;
  final List<String> headers;
  final List<List<Object>> rows;
  final String? scope;

  List<Object>? get totals {
    if (rows.isEmpty) return null;
    return [
      'Total',
      for (var column = 1; column < headers.length; column++)
        rows.first[column] is int
            ? rows.fold<int>(0, (sum, row) => sum + (row[column] as int))
            : '',
    ];
  }
}

enum AdminReportType {
  users('Registros por rol'),
  listings('Publicaciones comerciales'),
  phases('Distribución por fase'),
  categories('Categorías agrícolas'),
  provinces('Estadísticas por provincia'),
  references('Referencias del catálogo');

  const AdminReportType(this.label);
  final String label;

  bool get isSnapshot => this == references;

  AdminReport build(AdminStatistics data) {
    return switch (this) {
      users => AdminReport(
        title: label,
        headers: const [
          'Fecha',
          'Usuarios',
          'Productores',
          'Compradores',
          'Administradores',
        ],
        rows: [
          for (final day in data.daily)
            [
              AdminReportRange.isoDate(day.date),
              day.users,
              day.producers,
              day.buyers,
              day.admins,
            ],
        ],
        scope: 'Altas por fecha de registro. El rol es el actual.',
      ),
      listings => AdminReport(
        title: label,
        headers: const [
          'Fecha',
          'Publicaciones',
          'Visibles',
          'Visibles con stock',
        ],
        rows: [
          for (final day in data.daily)
            [
              AdminReportRange.isoDate(day.date),
              day.listings,
              day.visible,
              day.available,
            ],
        ],
        scope: 'Publicaciones creadas en el período. Visibilidad y stock actuales.',
      ),
      phases => _listingsReport(
        data.phases,
        'Fase',
        'Publicaciones creadas en el período, agrupadas por su fase actual.',
      ),
      categories => _listingsReport(
        data.categories,
        'Categoría',
        'Categorías vigentes y publicaciones creadas en el período.',
      ),
      provinces => AdminReport(
        title: label,
        headers: const [
          'Provincia',
          'Productores registrados',
          'Publicaciones',
        ],
        rows: [
          for (final row in data.provinces)
            [row.name, row.producers, row.listings],
        ],
        scope: 'Registros del período según la provincia pública actual del productor.',
      ),
      references => AdminReport(
        title: label,
        headers: const ['Categoría', 'Estado', 'Referencias', 'Sinónimos'],
        rows: [
          for (final row in data.references)
            [row.category, row.status, row.references, row.synonyms],
        ],
        scope: 'Inventario actual del catálogo agrícola.',
      ),
    };
  }

  AdminReport _listingsReport(
    List<AdminCount> counts,
    String heading,
    String scope,
  ) => AdminReport(
    title: label,
    headers: [heading, 'Publicaciones'],
    rows: [
      for (final count in counts) [count.label, count.total],
    ],
    scope: scope,
  );
}
