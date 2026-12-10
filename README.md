# Portal Vanguardia — actualización corregida

Esta entrega restaura el acceso público a los rankings y conserva la actualización de los cuatro códigos de registro.

## Archivos
- `index.html`, `app.js`, `styles.css`: aplicación web.
- `config.js`: configuración Supabase proporcionada para este proyecto.
- `config.example.js`: plantilla de configuración.
- `supabase-migration-codigos-y-mantenimiento.sql`: migración para la instalación existente.
- `assets/`: emblema y sonido de notificación.

## Instalación
1. Haz una copia de seguridad de Supabase.
2. En SQL Editor crea una consulta nueva y ejecuta SOLO `supabase-migration-codigos-y-mantenimiento.sql`. No borres ni vuelvas a ejecutar el SQL consolidado anterior.
3. Sustituye los archivos de la web por los de esta carpeta, conservando la ruta `assets/`.
4. Recarga la web. Si la API todavía no reconoce la función RPC, espera unos segundos y vuelve a cargar; la migración solicita la recarga del esquema PostgREST.

## Funciones restauradas
- Botón `Solo ranking · Entrar sin iniciar sesión`.
- Rankings públicos general y de oficiales consultados desde `public_rankings`.
- Las cuentas `maintenance` quedan excluidas de la vista pública y de los listados de personal.
- Las cuentas de mantenimiento conservan el acceso administrativo dentro del portal.
- Los códigos iniciales se guardan como hashes en Supabase: oficial, director de unidad, subinspector y mantenimiento.

## Importante
- La migración está pensada para ejecutarse una sola vez sobre el esquema anterior de Portal Vanguardia. No es un SQL para un proyecto Supabase vacío.
- No se ha ejecutado contra tu instancia real de Supabase, por lo que no puedo certificar el resultado remoto. Si SQL Editor muestra un error, no sigas con el despliegue: guarda el mensaje completo para corregirlo.
- `config.js` conserva la URL y la clave publishable que proporcionaste. Nunca añadas una clave `service_role` a archivos del navegador.


## Registro sin correo electrónico

Esta versión solicita únicamente nombre de usuario y contraseña. Para mantener Supabase Auth sin pedir correos reales, el cliente genera un identificador sintético `usuario@usuarios.portal-vanguardia.invalid`; no se envía correo a esa dirección.

### Pasos necesarios en Supabase
1. Ejecuta `supabase-migration-sin-correo.sql` después de la migración de cuatro códigos ya aplicada. No borres ni repitas el SQL anterior.
2. En Supabase abre Authentication → Sign In / Providers → Email y desactiva **Confirm email**. Guarda los cambios.
3. Publica los archivos `index.html`, `app.js`, `styles.css`, `config.js` y la carpeta `assets`.
4. Comprueba el registro con un nombre de usuario nuevo. Los nombres permitidos tienen de 3 a 30 caracteres: letras minúsculas sin tilde, números, punto, guion y guion bajo.

### Importante sobre cuentas anteriores
Las cuentas creadas anteriormente con correos reales no se convierten automáticamente a identificadores sintéticos. Si vas a eliminar la cuenta antigua, hazlo solo después de comprobar que no contiene perfiles/datos que quieras conservar. Los usuarios antiguos que quieras conservar necesitarán una migración individual de su identificador Auth antes de usar el nuevo inicio de sesión.

Nunca pongas la clave `service_role` en `config.js`. La configuración incluida conserva la URL y la clave pública de Supabase.


## Instalación limpia nueva (versión con presencia)
1. Este paquete incluye `Portal_Vanguardia_INSTALACION_TOTAL_DESDE_CERO.sql` fuera del ZIP.
2. El SQL elimina las cuentas de `auth.users` y las tablas conocidas del portal. Úsalo solo en un proyecto Supabase dedicado exclusivamente a Portal Vanguardia.
3. Ejecuta el SQL completo una sola vez.
4. En Authentication > Sign In / Providers > Email, desactiva Confirm email.
5. Mantén `config.js` con tu URL y clave publishable/anon; nunca pongas service_role en el navegador.
6. Sube el contenido del ZIP a tu hosting.

Roles: Director, Subdirector, Director de unidad y Mantenimiento son administrativos. Subinspector es un rango de soldado. El código de Mantenimiento no se puede ver ni cambiar desde la web.
Disponibilidad: heartbeat cada 20 segundos; la vista disponible caduca a los 65 segundos sin señal. `pagehide` intenta marcar offline inmediatamente, pero la caducidad del servidor es el respaldo fiable.
