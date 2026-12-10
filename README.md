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
