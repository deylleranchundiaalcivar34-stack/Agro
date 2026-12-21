# Perfil público del productor — cierre focalizado

Navegación al detalle real por ID, con revalidación de publicación y refresco al
regresar, manteniendo el perfil y su desplazamiento. Se ocultan los indicadores
visuales de reputación sin modificar datos ni lógica de valoraciones.

Los recorridos reutilizan `rec05_listar`, sus permisos y el mapa compartido,
filtrados por ID del productor y estados programada/en_curso. No se leen tablas
de recorridos internos ni solicitudes. Se mantienen la caducidad y revocación
gestionadas por el modelo existente; desde un mapa concreto, Atrás vuelve al perfil.

Pendiente de verificar en servidor: el contrato debe entregar el UUID del productor
en `productor`, como espera el modelo existente. Una respuesta antigua con nombres
no permite asociar rutas con seguridad y se oculta, sin inferir identidades.
No se amplían permisos ni se modifica Supabase. Comprobación real con dos cuentas
pendiente; la validación local usa servicios simulados y las pruebas existentes.
