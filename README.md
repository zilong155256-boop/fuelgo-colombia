# Ruta5 Colombia

Aplicación estática para Cloudflare Pages. La portada abre `/cupones` y la navegación incluye Inicio, Cupones, Estaciones, Beneficios y Mi cuenta.

## Activar los servicios de la cuenta

1. Aplicar `supabase/migrations/202612060001_ruta5_platform.sql` una vez en el proyecto Supabase vinculado. Se puede usar el SQL Editor del proyecto o el proceso de migraciones de Supabase con una cuenta autorizada. La clave publicable del sitio no puede ejecutar migraciones.
2. En Supabase Auth, mantener la confirmación por correo y autorizar la URL exacta `https://mexico-app.fuelgo-colombia1.pages.dev/cupones` para los enlaces de autenticación. Configurar SMTP de producción si el proyecto sigue usando el límite de envío del servicio integrado.
3. Cargar en `ruta5_offers` solamente campañas verificadas, con URL pública de condiciones, fechas, municipio y descuento. Publicar cada campaña cuando esté lista y asignar a cada funcionario autorizado una fila en `ruta5_offer_staff` para la oferta y estación correspondientes. Los descuentos se aplican en la estación. El QR no ejecuta un pago.
4. Activar `ruta5_settings.support_enabled` cuando el equipo pueda atender las solicitudes en `ruta5_support`. La respuesta guardada por el equipo aparece en la cuenta del usuario.

La migración no instala promociones, órdenes, estaciones asociadas ni registros de prueba. Las tablas de cuenta están protegidas por RLS. La confirmación del canje comprueba los permisos de la estación y registra el canje, el movimiento y la notificación en una transacción. Solo se otorgan los puntos configurados para el canje confirmado.

## Fuentes de datos y alcance

- La consulta local usa los valores de gasolina corriente y ACPM de la Circular CREG 381 de 2026, vigentes a partir del 1 de diciembre de 2026. La interfaz muestra la fecha y enlaza a la CREG, SICOM y UPME. No hay integración de precios por estación o por marca en tiempo real.
- La búsqueda de estaciones abre Google Maps. La ubicación es voluntaria y no se almacena en Ruta5.
- El cliente no guarda contraseñas ni migra registros de la antigua vista de simulación. Las órdenes de la cuenta corresponden a canjes confirmados. Los premios de membresía se muestran como no habilitados hasta contar con un programa real.
- `assets/vendor/qrcode.js` (MIT) y `assets/vendor/jsQR.js` (Apache 2.0) se cargan únicamente para mostrar o leer un QR.
