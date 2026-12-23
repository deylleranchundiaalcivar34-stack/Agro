import 'package:shared_preferences/shared_preferences.dart';

enum ProductSearchScope { catalogue, publications, organic }

/// Solo términos confirmados de productos; nunca conversaciones o consultas administrativas.
class ProductSearchHistory {
  ProductSearchHistory({
    Future<List<String>?> Function(String)? read,
    Future<void> Function(String, List<String>)? write,
  }) : _read = read ?? ((key) => SharedPreferencesAsync().getStringList(key)),
       _write =
           write ??
           ((key, items) => SharedPreferencesAsync().setStringList(key, items));

  static final instance = ProductSearchHistory();
  static const limit = 12;
  final Future<List<String>?> Function(String) _read;
  final Future<void> Function(String, List<String>) _write;
  Future<void>? _pending;

  Future<List<String>> load(String account, ProductSearchScope scope) =>
      _run(account, scope, null);

  Future<List<String>> remember(
    String account,
    ProductSearchScope scope,
    String value,
  ) {
    final term = value.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (term.isEmpty || term.length > 120) return load(account, scope);
    return _run(
      account,
      scope,
      (items) => [
        term,
        ...items.where((item) => item.toLowerCase() != term.toLowerCase()),
      ].take(limit).toList(),
    );
  }

  Future<List<String>> remove(
    String account,
    ProductSearchScope scope,
    String value,
  ) => _run(
    account,
    scope,
    (items) => items.where((item) => item != value).toList(),
  );

  Future<List<String>> clear(String account, ProductSearchScope scope) =>
      _run(account, scope, (_) => []);

  Future<List<String>> _run(
    String account,
    ProductSearchScope scope,
    List<String> Function(List<String>)? update,
  ) {
    if (account.isEmpty) return Future.value([]);
    final key =
        'product_search_v1.${Uri.encodeComponent(account)}.${scope.name}';
    // Serializar también las lecturas evita perder eliminaciones o términos simultáneos.
    final operation = (_pending ?? Future<void>.value()).then((_) async {
      final items = (await _read(key) ?? []).take(limit).toList();
      if (update == null) return items;
      final result = update(items);
      await _write(key, result);
      return result;
    });
    _pending = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return operation;
  }
}
