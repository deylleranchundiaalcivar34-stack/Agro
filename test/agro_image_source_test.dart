import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/core/network/agro_image_source.dart';

void main() {
  const photo =
      'https://res.cloudinary.com/ktfyc8rj/image/upload/v123/productos/mora.jpg';

  test('miniaturas usan variantes estables sin alterar la foto original', () {
    expect(
      AgroImageSource.thumbnail(photo, 270),
      'https://res.cloudinary.com/ktfyc8rj/image/upload/'
      'f_auto,q_auto,c_limit,w_512/v123/productos/mora.jpg',
    );
    expect(
      AgroImageSource.thumbnail(photo, 271),
      AgroImageSource.thumbnail(photo, 270),
    );
    expect(AgroImageSource.thumbnail(photo, 900), contains('w_1024'));
    expect(AgroImageSource.thumbnail(photo, 5000), contains('w_1024'));
    expect(photo, isNot(contains('q_auto')));
  });

  test('detalle permite mas resolucion y conserva proporcion', () {
    final detail = AgroImageSource.detail(photo, 1550);
    expect(detail, contains('q_auto:best,c_limit,w_1600'));
    expect(detail, isNot(contains('c_fill')));
    expect(AgroImageSource.detail(photo, 5000), contains('w_2048'));
  });

  test('otros proveedores y entregas firmadas no se modifican', () {
    const storage =
        'https://example.supabase.co/storage/v1/object/public/mora.jpg';
    const signed =
        'https://res.cloudinary.com/ktfyc8rj/image/upload/s--firma--/v123/mora.jpg';
    expect(AgroImageSource.thumbnail(storage, 128), storage);
    expect(AgroImageSource.thumbnail(signed, 128), signed);
    expect(
      AgroImageSource.thumbnail(
        'http://res.cloudinary.com/a/image/upload/x',
        128,
      ),
      'http://res.cloudinary.com/a/image/upload/x',
    );
  });

  test('anchura fisica acotada para la decodificacion', () {
    expect(AgroImageSource.pixels(56, 3), 168);
    expect(AgroImageSource.pixels(1000, 3), 2048);
    expect(AgroImageSource.pixels(0, 3), 1);
  });
}
