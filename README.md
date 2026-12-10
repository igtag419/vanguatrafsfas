# Portal Vanguardia

Aplicación web inicial independiente del antiguo portal GOAE. Incluye registro/inicio de sesión, paneles según rol, rankings, solicitudes de Formación Básica, aceptación exclusiva por un oficial, finalización con +5 puntos, mensajería privada, ajustes de puntos y congelación de rango de oficiales.

## Archivos
- `index.html`: estructura de la web.
- `styles.css`: identidad visual en pergamino envejecido, marrón y dorado.
- `app.js`: lógica de interfaz y llamadas a Supabase.
- `config.example.js`: plantilla de configuración.
- `supabase-schema.sql`: tablas, rangos de soldados, funciones y políticas de seguridad.
- `assets/alarm.wav`: sonido de alerta local.

## Antes de publicarlo
1. Crea o selecciona el proyecto Supabase destinado exclusivamente a Portal Vanguardia.
2. Ejecuta `supabase-schema.sql` en SQL Editor. Si ya ejecutaste un esquema antiguo en ese proyecto, no lo ejecutes a ciegas: revisa primero las tablas existentes o usa un proyecto nuevo.
3. Copia `config.example.js` y renombra la copia a `config.js`.
4. Introduce en `config.js` la Project URL y la clave publishable (anon). Nunca uses la `service_role`.
5. Activa la confirmación de correo si deseas verificar las cuentas.
6. Crea tu cuenta y promueve la cuenta del Director con el SQL comentado al final del esquema. Hazlo solo para la cuenta correcta.
7. En Supabase, activa Realtime para `training_requests` (Database > Publications / publicación `supabase_realtime`).
8. Publica los archivos estáticos en un repositorio nuevo de GitHub y conéctalo a Vercel.

## Roles
El registro público de ranker no pregunta rama: todas las cuentas pertenecen a La Vanguardia · Dirección de Seguridad. Existe un formulario separado «Crear cuenta de oficial»; esas solicitudes quedan como `pending` y solo Director/Subdirector pueden aprobarlas desde la base de datos mediante `approve_officer_account`. Los roles `director` y `subdirector` se asignan por administración segura en Supabase. Nunca se ofrece al usuario la posibilidad de elegirse un rol privilegiado.

## Rangos
Los umbrales confirmados de Dirección de Seguridad se incluyen en el SQL:
Cadete 0, Agente 5, Agente Superior 15, Subinspector 35, Inspector Adjunto 60, Inspector 95, Inspector Jefe 125, Sargento 225, Sargento Mayor 325.

Se ha incluido también la escala de Ejército de Tierra de la tabla anterior como segunda rama, por si se utiliza. Los rangos de oficiales y sus umbrales NO se han inventado: la tabla queda preparada para definirlos posteriormente.

## Limitaciones de esta primera entrega
- La interfaz es una base funcional inicial; faltan pantallas administrativas más completas, edición de perfil/fotografía, gestión de rangos de oficiales y herramientas de búsqueda avanzada.
- El sonido de notificación funciona cuando la página está abierta y Realtime está habilitado; los navegadores pueden bloquear audio hasta que el oficial interactúe con la página. Para alertas cuando la web está cerrada se necesitarían notificaciones push y permisos del navegador.
- La política de notas permite lectura a todos los oficiales y dirección, tal como se acordó; los rankers no pueden leerlas.
- Revisa y prueba las políticas RLS con cuentas de prueba antes de usar datos reales. Este paquete es un primer esqueleto de implementación, no una auditoría de seguridad ni un despliegue ya configurado.
