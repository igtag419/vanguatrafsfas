# Portal Vanguardia

## Contenido
- `index.html`, `styles.css`, `app.js`: aplicación web.
- `config.js`: configuración Supabase proporcionada para este proyecto; se conserva sin modificar.
- `supabase-migration-codigos-y-mantenimiento.sql`: migración para la base de datos existente.
- `assets/`: emblema y alarma.

## Instalación
1. Haz una copia de seguridad de Supabase antes de modificar la base de datos.
2. En Supabase → SQL Editor → New query, pega y ejecuta UNA SOLA VEZ `supabase-migration-codigos-y-mantenimiento.sql`. No borres ni vuelvas a ejecutar los SQL anteriores.
3. Publica los archivos del ZIP en el hosting, conservando la carpeta `assets`. `config.js` debe quedar junto a `index.html`.
4. Comprueba el registro con los cuatro códigos iniciales indicados por el administrador del proyecto.

## Códigos iniciales
La migración establece los cuatro códigos compartidos acordados en la conversación: oficial normal, director de unidad, subinspector y mantenimiento. Los códigos se almacenan como hashes. La cuenta de mantenimiento tiene rol `maintenance`, permisos administrativos y queda excluida de rankings/listados de perfiles.

## Seguridad
- Nunca publiques la clave `service_role`.
- Los códigos iniciales son compartidos: entrégalos solo a personas autorizadas y cámbialos desde Administración.
- `maintenance` queda excluido de la política de lectura de perfiles para otros usuarios y de la vista pública de rankings.
