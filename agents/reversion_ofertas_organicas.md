# Reversión local de ofertas orgánicas

Base: rama feature/products-crud, HEAD a4614fa. Se comparó el diff completo con esa referencia y se consultó agents/integracion_agro_comprador.md. No se encontró PDF de formalización en el repositorio.

Se retiraron el estado y las RPC de ofertas en modelo, repositorio y ViewModel; el control de oferta en el detalle y las publicaciones; la pestaña y tarjetas de ofertas en Comprar; el widget organic_offers.dart y las cuatro pruebas específicas de ofertas y chat. Se retiraron las migraciones locales sin seguimiento 20261116_organic_offers.sql y 20261117_organic_offers_marketplace_chat.sql. Se restauró product_delete_button.dart a la base, eliminando la condición que ocultaba todo el control para orgánicos. No se modificó el módulo de chat existente.

Se conservaron la transición desde Canales alternativos, las recomendaciones, la permanencia en Mis publicaciones y la exclusión del catálogo de ventas de a4614fa. Se conservaron el diagnóstico de lectura, el ajuste del botón de publicar y su prueba de pantalla pequeña, la compatibilidad de lectura de unidad y la prueba UTF-8. Se retiraron solo los casos de pruebas ligados a ofertas.

El respaldo recuperable está en agents/respaldo_reversion_ofertas_20261117.zip: incluye los archivos completos anteriores a la reversión, las migraciones y pruebas retiradas, y el diff de archivos seguidos. Para recuperar, extraer y copiar únicamente las rutas deseadas, revisando los cambios actuales.

Verificación: flutter analyze --no-pub terminó sin incidencias; flutter test --no-pub con los 17 archivos de Productos, publicaciones, catálogo y orgánico terminó con 182 pruebas aprobadas. git diff --check pasó. El primer análisis encontró los Dart del respaldo sin comprimir; se comprimió y el análisis posterior pasó. Los intentos en el entorno restringido quedaron sin salida y se ejecutaron fuera de él.

Pendiente: verificar el recorrido en el teléfono con la configuración habitual. No se consultó ni modificó Supabase remoto; su estado desplegado no está confirmado. No se cambió de rama, no se modificó Agro-comprador ni se hizo commit o push.
