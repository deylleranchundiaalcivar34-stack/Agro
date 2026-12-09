# Mapa: línea base y comparación focalizada

Prueba controlada con reloj simulado de Flutter y repositorios de prueba: ubicaciones 500 ms y productos 500 ms. Sin peticiones remotas ni escrituras.

| Comportamiento | Antes | Después |
|---|---|---|
| Mapa visible al primer frame | No | Sí |
| Mapa visible a 500 ms, con productores pendientes | No | Sí |
| Datos terminados | 1000 ms simulados | 1000 ms simulados |
| Consultas lógicas | 1 ubicaciones + 1 productos | 1 ubicaciones + 1 productos |

La prueba excluye teselas de red para aislar el bloqueo por datos. Otros tests controlan teselas pendientes y fallidas. No se atribuye una mejora de velocidad de internet.

Observación posterior en Android Emulator, modo debug, Flutter 3.47.7: productores 1044 ms (dos operaciones de repositorio); teselas iniciales 1497 ms desde crear la vista. Una muestra, sin comparación real anterior equivalente. Volver Inicio → Mapa produjo cero cargas de productores adicionales (contador 1 → 1). Las consultas lógicas no cuentan posibles reintentos HTTP internos.

Cobertura: caché y cargas concurrentes, errores y reintentos conservando datos, timeout y respuestas tardías, cámara y búsqueda al volver al módulo, permisos/GPS, filtros, panel de ruta, movimiento reducido y pantalla de 320 × 568 con texto ampliado. La bienvenida conserva su ilustración decorativa; los indicadores de carga usan la marca compartida.
