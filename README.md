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


## Instalación corregida (versión unificada)

1. Ejecuta únicamente `supabase-migration-unica.sql` en Supabase SQL Editor. Este archivo consolida el esquema y las migraciones anteriores; no borra cuentas ni datos existentes.
2. En Supabase Authentication desactiva **Confirm email** (Sign In / Providers / Email), porque el acceso usa nombre de usuario y contraseña con un identificador sintético interno.
3. Publica `index.html`, `app.js`, `styles.css`, `config.js` y la carpeta `assets`. Conserva tu `config.js` actual.
4. Los cuatro códigos iniciales son: `42093026` (Oficial), `420930267` (Director de unidad), `42880281` (Subinspector) y `penefresa` (Mantenimiento). Se introducen en el registro de personal; la base de datos asigna el rol.
5. Mantenimiento tiene permisos administrativos, pero no aparece en rankings, listas de personal ni destinatarios.

**Importante:** no ejecutes además las migraciones SQL antiguas del ZIP. La comprobación realizada aquí cubre sintaxis JavaScript y estructura ZIP; no equivale a una prueba real contra tu instancia Supabase.
