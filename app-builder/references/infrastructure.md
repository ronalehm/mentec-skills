# Infraestructura independiente (A4, A5, A6, A11)

## A4. Principio

Cada aplicación tiene: repositorio GitHub propio, aplicación Clerk propia, proyecto Neon propio y, al llegar al despliegue, proyecto Vercel propio.

- No compartir claves, bases de datos ni instancias de autenticación entre aplicaciones.
- Separar desarrollo, pruebas y producción.
- La ausencia de Vercel no bloquea el bootstrap local.

## A5. Clerk (https://dashboard.clerk.com)

1. Crear una aplicación independiente.
2. Configurar el ambiente Development.
3. Obtener Publishable Key y Secret Key.
4. Verificar los mecanismos de registro e inicio de sesión que requiere el template.

El usuario copia las claves directamente a `.env.local`; nunca las comparte en el chat.

## A6. Neon (https://console.neon.tech)

1. Crear un proyecto independiente.
2. Identificar la rama de desarrollo y su base de datos.
3. Obtener la connection string pooled y la directa (sin pooler).
4. Verificar que ambas pertenezcan al mismo proyecto, rama y base previstos (usar la verificación de destino de `bootstrap.md`, A7).

No migrar contra producción por error.

## A11. Webhook de Clerk

Inspeccionar primero el endpoint y los eventos que soporta la versión instalada. Hoy: `POST /api/webhooks/clerk`, evento implementado `user.deleted`.

Desarrollo local con Cloudflare Quick Tunnel:

```powershell
cloudflared --version
```

Si falta, guiar su instalación según el SO. En una segunda terminal (con Next.js corriendo; usar el puerto real):

```powershell
cloudflared tunnel --url http://localhost:3000
```

1. Registrar la URL temporal generada.
2. En Clerk, crear el endpoint `https://DOMINIO_GENERADO/api/webhooks/clerk` seleccionando solo los eventos implementados.
3. Copiar el Signing Secret a `.env.local` (`CLERK_WEBHOOK_SIGNING_SECRET`).
4. Reiniciar Next.js para cargar el secreto.
5. Mantener activos Next.js y Cloudflare a la vez.
6. Enviar un evento de prueba desde Clerk y comprobar código HTTP y cuerpo.

Interpretación:

- Distinguir `200 ok` de `200 ignored`.
- Un ejemplo exitoso verifica entrega y procesamiento, no que haya cambio real en Neon.
- Los efectos reales se validan solo con cuentas de prueba autorizadas. No eliminar la cuenta superadmin principal.

Reglas:

- Si el Quick Tunnel se reinicia y cambia la URL, actualizar el endpoint existente; no crear duplicados.
- No usar Quick Tunnel en producción.
- Cerrar el túnel cuando terminen las pruebas locales.
