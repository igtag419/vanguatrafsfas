# Portal Vanguardia — actualización de avatares y disponibilidad

Esta actualización trabaja sobre la aplicación existente. Conserva su estructura, estética institucional sepia/pergamino, autenticación por nombre de usuario y contraseña, recursos originales y configuración de Supabase.

## Contenido

- `index.html`, `app.js`, `styles.css`: aplicación web actualizada.
- `config.js`: configuración Supabase original del proyecto; se ha conservado sin modificar.
- `config.example.js`: plantilla para otras instalaciones.
- `assets/logo-vanguardia.webp`: logotipo original.
- `assets/alarm.wav`: sonido original de alarma.
- `sql/Portal_Vanguardia_INSTALACION_TOTAL_DESDE_CERO.sql`: SQL consolidado para una instalación limpia.
- `sql/Portal_Vanguardia_MIGRACION_AVATARES_DISPONIBILIDAD.sql`: migración para la base de datos ya instalada.

## Actualizar una instalación existente (lo recomendado)

1. Haz una copia de seguridad de Supabase antes de cambiar el esquema.
2. Abre Supabase → SQL Editor.
3. Ejecuta **una sola vez** `sql/Portal_Vanguardia_MIGRACION_AVATARES_DISPONIBILIDAD.sql`.
   - No ejecutes el SQL de instalación limpia sobre tu portal existente.
   - La migración no borra cuentas, perfiles, puntos, rangos, solicitudes ni mensajes.
   - Añade/asegura las columnas de imagen y presencia, crea la función segura de avatar y actualiza la vista de oficiales disponibles.
4. Actualiza los archivos del repositorio de GitHub con el contenido de este ZIP, manteniendo las rutas y carpetas.
5. Comprueba en Vercel que el nuevo despliegue termine correctamente.
6. Abre el portal, inicia sesión y prueba guardar, cambiar y eliminar una imagen desde «Mi imagen de representación».
7. Prueba la disponibilidad con dos sesiones distintas: activa en una cuenta oficial y comprueba la lista desde una cuenta de recluta.

## Instalación limpia desde cero

**Advertencia: el SQL de instalación limpia es destructivo.** Al principio elimina las tablas conocidas del portal y borra todas las cuentas de `auth.users`. Úsalo exclusivamente en un proyecto Supabase dedicado a Portal Vanguardia cuando realmente quieras empezar desde cero.

1. Haz una copia de seguridad si hay datos que quieras conservar.
2. En un proyecto Supabase nuevo/dedicado, ejecuta el archivo completo `sql/Portal_Vanguardia_INSTALACION_TOTAL_DESDE_CERO.sql`.
3. En Authentication → Sign In / Providers → Email, desactiva **Confirm email** para mantener el registro sin solicitar correo real.
4. Publica el contenido del ZIP en Vercel.

No ejecutes este archivo destructivo para actualizar una instalación que ya contiene cuentas o datos.

## Avatares

- Cada usuario puede introducir una URL pública HTTPS, ver una vista previa y guardar, cambiar o eliminar su imagen.
- Las imágenes se seleccionan desde el dispositivo y se suben al bucket `officer-avatars` de Supabase Storage. En `profiles.photo_url` se guarda únicamente la ruta del objeto, nunca el archivo ni una URL escrita por el usuario.
- Cada miembro solo puede subir, reemplazar o borrar archivos dentro de su propia carpeta (`UUID/avatar.ext`). Las imágenes se sirven desde el bucket para que puedan verse en las tarjetas de oficiales disponibles.
- La base de datos rechaza URLs que no sean HTTPS o que superen el límite de longitud.
- Si no hay imagen, o si no se carga, se muestran las iniciales.
- No se requiere subir una fotografía ni se utiliza almacenamiento de archivos de Supabase.

## Disponibilidad y lista de oficiales

- El heartbeat se renueva cada 20 segundos.
- La vista `available_officers` solo devuelve nombre visible e imagen de oficiales elegibles cuya señal tenga menos de 65 segundos.
- La lista de Formación Básica se consulta de nuevo cada 8 segundos, sin recargar la página. Este refresco periódico evita exponer los datos privados de `profiles` mediante una suscripción Realtime.
- Si el navegador se cierra o pierde conexión, la presencia caduca aunque `pagehide` no llegue a ejecutarse.
- Mantenimiento conserva sus permisos administrativos, pero no puede activar disponibilidad, aceptar solicitudes como oficial ni aparecer en la lista de oficiales disponibles.
- El botón de disponibilidad utiliza las funciones RPC existentes y actualizadas.

## Alertas de nuevas solicitudes

- Los oficiales reales (no Mantenimiento) mantienen una suscripción Realtime a nuevas filas de `training_requests`.
- Antes de emitir una alerta, el cliente comprueba con `my_availability_effective` que la sesión está conectada y disponible.
- La alerta utiliza el recurso original `assets/alarm.wav`, una alerta visual y una notificación del navegador si se ha concedido permiso.
- El navegador puede bloquear audio o notificaciones hasta que el usuario interactúe con la página. El portal intenta preparar el audio y solicitar permiso en la primera interacción; el aviso visual de la aplicación permanece como respaldo.

## Roles, rangos y puntos

- Director, Subdirector, Director de unidad y Mantenimiento conservan la condición administrativa.
- Mantenimiento queda excluido de rankings, listados de personal y disponibilidad de oficiales.
- Subinspector sigue siendo un rango normal de soldado.
- Se conserva el cálculo automático de rangos de soldados y oficiales y la excepción de rangos congelados.
- No se inventan umbrales de puntos para oficiales: se mantienen los valores configurados en `officer_rank_thresholds`.

## Configuración y seguridad

- `config.js` se ha conservado exactamente como venía en el ZIP original.
- La aplicación utiliza la URL y la clave publishable/anon del proyecto. No se ha añadido ni expuesto ninguna clave `service_role`.
- Se refuerza RLS en `profiles`: los miembros normales solo pueden leer su propio perfil; el personal autorizado conserva el acceso de gestión. La lista de oficiales disponibles usa una vista limitada a `display_name` y `photo_url`; no devuelve correos, UUID, mensajes ni información administrativa. El selector de reportes utiliza un directorio separado y mínimo (`id`, `display_name`) que excluye Mantenimiento.
- La función de avatar no concede escritura directa sobre `profiles`: el usuario solo puede modificar su propia imagen.
- La autenticación sigue usando nombre de usuario y contraseña, con el identificador sintético interno que ya utilizaba la aplicación. No se pide correo al usuario.

## Comprobaciones y limitaciones

Se puede comprobar localmente la sintaxis JavaScript, las referencias de los controles y la integridad del ZIP. No se puede verificar desde este entorno la ejecución real de SQL en tu instancia, las políticas activas en tu proyecto, el funcionamiento de Realtime remoto ni el despliegue de Vercel. Esas comprobaciones deben hacerse después de aplicar la migración en tu Supabase.

Si Supabase devuelve un error al ejecutar el SQL, no continúes con el despliegue hasta revisar el mensaje completo.


## Cambios de interfaz

- Se ha mejorado la legibilidad, el espaciado y la jerarquía visual sin abandonar la identidad pergamino/sepia/beige/marrón/dorado.
- Navegación y botones con áreas de pulsación más cómodas, estados de foco visibles y respuestas visuales discretas.
- Formularios con campos más claros y cómodos; se eliminaron etiquetas vacías que generaban huecos innecesarios.
- Tarjetas, tablas, estados y listas con mayor separación y contraste; tablas desplazables en pantallas pequeñas.
- Diseño adaptable a móvil y escritorio, con respeto a la preferencia del sistema para reducir animaciones.
- Se conservaron las funciones, roles, permisos, configuración, recursos gráficos y sonido existentes.


## Actualización visual adicional
Esta versión incorpora un rediseño más visible de cabecera, navegación, tarjetas y tablas.
Se añade `assets/logo-vanguardia.png` como formato alternativo para el emblema y un
respaldo tipográfico si el navegador no puede cargar el archivo. Al publicar, conserva
la carpeta `assets` completa junto a `index.html`, `app.js` y `styles.css`.
No requiere ejecutar SQL ni modifica la configuración de Supabase.


## Activar avatares por subida de archivos

Si ya ejecutaste la migración anterior de avatares y disponibilidad, ejecuta también una vez `sql/Portal_Vanguardia_MIGRACION_AVATARES_STORAGE.sql` en Supabase SQL Editor. Esta migración crea el bucket `officer-avatars`, limita la escritura a la carpeta de cada usuario y añade la función `set_my_photo_path`. No borra datos ni requiere claves secretas.

En el portal, cada miembro puede elegir PNG, JPG, WEBP o GIF de hasta 5 MB desde su dispositivo. La imagen se guarda en Supabase Storage; ya no hay que pegar una URL.


## SQL único consolidado

El proyecto incluye un único SQL: `sql/Portal_Vanguardia_INSTALACION_UNICA_COMPLETA.sql`. Incluye esquema, roles, rangos de soldados, escalafón separado de oficiales, congelación individual, disponibilidad, notificaciones y Supabase Storage para avatares.

**ATENCIÓN: es una reinstalación destructiva de Portal Vanguardia.** Elimina los perfiles, datos y cuentas Auth vinculadas a filas de `public.profiles` de este portal. No elimina cuentas Auth ajenas sin perfil en el portal. Haz una copia de seguridad antes. No ejecutes SQL antiguos adicionales.

Los rangos de oficiales se recalculan por trigger al insertar perfiles o cambiar puntos/rol/congelación. Al descongelar, el rango se ajusta a los puntos actuales. Rankers y soldados conservan su tabla y progresión independientes.

### Aviso visual de admisión en tiempo real
- Al aceptar un recluta, la suscripción Realtime de su propia cuenta muestra un aviso superpuesto destacado sin recargar la página. Incluye el nombre y el avatar del oficial asignado, además del texto de enlistamiento solicitado.
- El aviso se recupera al volver a iniciar sesión si la aceptación ocurrió mientras el recluta estaba desconectado.
- Antes de desplegar esta versión, ejecutar una sola vez `sql/MIGRACION_AVISO_ADMISION_REALTIME.sql` en el SQL Editor de Supabase. La migración crea una función RPC que sólo permite al recluta consultar el nombre y avatar del oficial de su propia solicitud aceptada; también configura como público el bucket de avatares, ya que el portal muestra esas imágenes mediante URL pública.
- La sintaxis de `app.js` y la integridad del ZIP se han comprobado localmente. El funcionamiento de Realtime, la ejecución SQL y la carga real de imágenes deben confirmarse en el proyecto Supabase/Vercel.

## Eliminación de perfiles autorizada

Esta función permite eliminar una cuenta y su perfil desde **Gestión de miembros** únicamente a:
- Director de unidad (`unit_director`; el valor antiguo `director` se trata como alias del mismo cargo).
- Subdirector (`subdirector`).
- Mantenimiento (`maintenance`).

Oficiales, soldados y reclutas no reciben el botón ni autorización del servidor. No se permite eliminar la propia cuenta ni `ElPana46_T` (cuenta protegida expresamente). La función de servidor vuelve a comprobar los permisos; ocultar el botón no es la única protección.

### Instalación
1. Ejecuta una sola vez `sql/MIGRACION_ELIMINACION_PERFILES_AUTORIZADA.sql` en Supabase → SQL Editor. Crea un archivo histórico privado y prepara las referencias históricas para que el borrado no falle por claves foráneas.
2. En Supabase → Edge Functions, crea una función llamada `delete-profile` y publica el contenido de `supabase/functions/delete-profile/index.ts`. La función utiliza `SUPABASE_URL`, `SUPABASE_ANON_KEY` y `SUPABASE_SERVICE_ROLE_KEY` como secretos del entorno de Supabase. **Nunca copies la clave service_role a `config.js`, al navegador ni a Vercel como variable pública.**
3. Publica el proyecto web actualizado en GitHub/Vercel. Conserva tu `config.js` actual y la carpeta `assets`; el cambio de interfaz está en `app.js`.
4. Prueba primero con una cuenta de prueba que no sea `ElPana46_T`. Comprueba que el usuario desaparece de Authentication y que queda un registro en `profile_deletion_archive`.

Antes de borrar un perfil, el servidor guarda una copia JSON de su perfil y de sus solicitudes, puntos, notas, mensajes y auditoría relacionados. Después elimina la cuenta de Auth; los registros dependientes que usan borrado en cascada pueden desaparecer de sus tablas originales, pero quedan conservados en el archivo histórico privado. Los registros de auditoría que apuntaban al usuario quedan desvinculados para no bloquear el borrado.

**Importante:** el segundo perfil que mencionaste no se ha añadido todavía a la lista de protección porque aún no tenemos su nombre de usuario. Si también debe quedar protegido, añádelo a la comprobación de `delete_profile_with_archive` antes de desplegar.
