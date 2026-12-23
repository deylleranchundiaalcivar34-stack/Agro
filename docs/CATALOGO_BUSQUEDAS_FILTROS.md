# Catálogo, filtros y búsquedas recientes

## Alcance

Comprar y Mis publicaciones siguen usando `ProductsCatalogView`, sus repositorios,
tarjetas y navegación existentes. Inicio únicamente reutiliza la barra de búsqueda;
su organización no cambia. No se requieren SQL, despliegues ni dependencias nuevas.

## Criterios efectivos

| Contexto | Filtros y origen | Conteo |
| --- | --- | --- |
| Comprar | Nombre/categoría, categoría exacta y fase en la consulta paginada existente del servidor; conserva restricciones de publicación y productor | Productos cargados mientras quedan páginas; productos encontrados cuando termina la consulta |
| Mis publicaciones | Nombre/categoría, categoría, fase y visibles/ocultos sobre la lista privada existente, aislada por productor | Coincidencias de la lista propia; los contadores generales de visibilidad están en Filtros |
| Ofertas orgánicas | Modo existente separado, con búsqueda local por nombre/zona sobre ofertas cargadas | Ofertas coincidentes cargadas; aviso y carga adicional cuando quedan páginas |

El orden sigue siendo fecha de publicación e ID descendentes. No se ofrece Ordenar
porque no existe un contrato de ordenación seleccionable. Tampoco se añaden filtros
de precio, distancia o stock: aplicarlos solo a una página ocultaría coincidencias.
Preventa conserva su disponibilidad futura y las tarjetas originales.

Categorías mantiene la selección única y los nombres configurados que ya acepta el
repositorio. Filtros agrupa fase, categoría y, para publicaciones propias, visibilidad.
Las selecciones permanecen en borrador hasta Mostrar resultados; Limpiar modifica
el borrador y cerrar o Regresar cancela. Los chips exteriores representan solamente
criterios aplicados y permiten quitarlos. Los estados sin coincidencias permiten
restablecer búsqueda y filtros, conservando una restricción de IDs del asistente.

La búsqueda mantiene su debounce de 400 ms. Confirmar cancela el debounce pendiente
y usa el mismo paginador, que descarta respuestas antiguas. Los campos permanecen
montados al cargar; volver del detalle conserva filtros y estado de la pantalla.
Los paneles respetan la duración global y la preferencia de movimiento reducido.

## Historial local y privacidad

`ProductSearchField` y `ProductSearchHistory` guardan hasta 12 términos confirmados,
normalizando espacios y evitando duplicados sin distinguir mayúsculas. Escribir,
limpiar el texto o recibir una búsqueda del asistente no registra términos por sí
solo. Seleccionar un reciente vuelve a ejecutar la búsqueda existente.

- Inicio y Comprar comparten `catalogue` dentro de la misma cuenta.
- Mis publicaciones utiliza `publications`; las ofertas orgánicas utilizan `organic`.
- SharedPreferencesAsync almacena listas locales bajo claves por cuenta y contexto.
- No se lee ni escribe historial anónimo, de vistas previas o administrativas.
- Cambiar de cuenta descarta texto y respuestas anteriores del historial. Las
  operaciones de almacenamiento se serializan para no perder borrados concurrentes.
- El usuario puede eliminar un término o borrar todo el contexto actual. Cerrar
  sesión no borra los historiales guardados; solo su propia cuenta puede volver a
  mostrarlos. No se integran credenciales, conversaciones ni búsquedas administrativas.
- Un fallo del almacenamiento informa que el historial no está disponible y permite
  seguir buscando. No modifica el consentimiento de Analytics.

## Validación y límites

Pruebas focalizadas cubren borrador/aplicar/cancelar/limpiar, categorías largas,
fase y visibilidad combinadas, regreso del detalle, una consulta al aplicar,
búsquedas rápidas con carga pendiente, historial y cambios de cuenta con lecturas
tardías, eliminación individual/total y fallos de almacenamiento. Se comprueban
pantallas de 320 px, texto ampliado y teclado simulado. Se reutilizan regresiones
de paginación, caché, roles, ofertas orgánicas y composición de navegación.

Resultado: 114 pruebas aprobadas en 14 archivos; una prueba previamente omitida
por su configuración permanece omitida. `flutter analyze --no-pub` no informa
errores ni advertencias; conserva avisos informativos del proyecto/SDK, incluida
la deprecación general de la importación Material en este Flutter.

Pendiente: revisar paneles, teclado real, scroll y regreso en Android. No se ha
compilado ni instalado una APK, ni se ha medido rendimiento físico en esta tarea.
