import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/features/products/data/models/preorder_policy.dart';

void main() {
  const policy = PreorderPolicy();
  final today = DateTime(2026, 12, 25);
  test(
    'Preventa exige fecha y admite hoy y el límite inclusivo de 15 días',
    () {
      expect(policy.validate(null, today: today), contains('Selecciona'));
      expect(policy.validate(today, today: today), isNull);
      expect(policy.validate(DateTime(2027, 1, 9), today: today), isNull);
      expect(policy.validate(DateTime(2027, 1, 10), today: today), isNotNull);
      expect(policy.validate(DateTime(2026, 12, 24), today: today), isNotNull);
    },
  );
  test('usa días civiles y el plazo comercial configurado', () {
    const short = PreorderPolicy(maxDays: 3);
    expect(
      short.validate(DateTime(2026, 12, 28, 23, 59), today: today),
      isNull,
    );
    expect(
      short.validate(DateTime(2026, 12, 29), today: today),
      contains('3 días'),
    );
    expect(short.lastDate(DateTime(2028, 2, 28)), DateTime(2028, 3, 2));
  });
}
