# MotoVerse API

API de MotoVerse, la red social motera. Funciona en **Cloudflare Workers** (plan gratuito) con la base de datos **D1 `rodada`** y los ficheros en **R2**. El login es con Google mediante **Firebase Authentication**.

- 102 endpoints de las 3 entregas, documentados en Swagger.
- Seguridad: HTTPS, Firebase App Check, límites de peticiones, token de Firebase, baneos, validación de datos y permisos.
- Código en TypeScript con [Hono](https://hono.dev) y `@hono/zod-openapi`.

## Estructura

```
api/
├── src/
│   ├── index.ts            Arranque: seguridad, rutas, Swagger, errores y limpieza diaria
│   ├── env.ts              Variables y bindings (DB, MEDIA, límites…)
│   ├── middleware/         App Check, token de Firebase, baneos, límites, cabeceras
│   ├── lib/                Utilidades: errores, ids, paginación, permisos, R2, notificaciones, logros
│   ├── schemas/            Esquemas de datos (validación + Swagger)
│   └── routes/             Endpoints agrupados por función
├── scripts/smoke-test.mjs  Prueba automática de todos los flujos en local
├── wrangler.jsonc          Configuración de Cloudflare
└── .dev.vars.example       Variables para probar en local
```

Las migraciones de la base de datos están en `../Base de datos/migrations` (ya aplicadas en la D1 `rodada` de Cloudflare).

## Probar en tu PC

Necesitas [Node.js 20 o superior](https://nodejs.org).

```bash
cd api
npm install
copy .dev.vars.example .dev.vars        # en Windows (en Mac/Linux: cp)
npm run db:migrate:local                # crea la base de datos local con las 31 tablas
npm run dev                             # arranca la API en http://127.0.0.1:8787
```

Abre **http://127.0.0.1:8787/docs** para ver el Swagger. Pulsa **Authorize** y escribe `dev:alvaro` como token: en local (`DEV_AUTH=true`) sirve cualquier `dev:<nombre>` sin Firebase. Lo primero es llamar a `POST /v1/auth/register`.

Para probar todos los flujos de golpe (con la API arrancada, en otra terminal):

```bash
npm run smoke
```

Para probar también la administración, crea un usuario administrador en la base local y pásalo:

```bash
npx wrangler d1 execute rodada --local --command "INSERT INTO users (id, firebase_uid, username, display_name, birth_date, is_admin) VALUES ('00000000-0000-7000-8000-000000000001', 'admin-test', 'admin_test', 'Admin', '1980-01-01', 1)"
set ADMIN_UID=admin-test && npm run smoke          # Windows
```

## Publicar en Cloudflare (cuando lo decidas)

Nada de esto está hecho todavía.

1. **Iniciar sesión**: `npx wrangler login`
2. **Crear el bucket de fotos**: `npx wrangler r2 bucket create rodada-media`
3. **Firebase**: en `wrangler.jsonc` cambia `FIREBASE_PROJECT_ID` y `FIREBASE_PROJECT_NUMBER` (Firebase → Configuración del proyecto). Activa App Check con Play Integrity para la app Android.
4. **Claves de R2** para los enlaces firmados (R2 → Gestionar tokens de API → permiso de lectura y escritura sobre `rodada-media`):
   ```bash
   npx wrangler secret put R2_ACCOUNT_ID
   npx wrangler secret put R2_ACCESS_KEY_ID
   npx wrangler secret put R2_SECRET_ACCESS_KEY
   ```
5. **Opcionales**:
   - `npx wrangler secret put ORS_API_KEY`: clave gratuita de [openrouteservice](https://openrouteservice.org) para el generador de rutas.
   - `npx wrangler secret put FCM_SERVICE_ACCOUNT`: JSON de una cuenta de servicio de Firebase para enviar notificaciones push.
6. **Publicar**: `npm run deploy`. La API queda en `https://rodada-api.<tu-cuenta>.workers.dev`.
7. **Proteger el Swagger**: en Cloudflare Zero Trust → Access → Aplicaciones, crea una aplicación para las rutas `/docs` y `/openapi.json` que solo permita tu email de Google (gratis hasta 50 personas). Si prefieres no tener Swagger en producción, pon `SWAGGER_ENABLED` a `"false"`.
8. **Hacerte administrador** (después de registrarte desde la app):
   ```bash
   npx wrangler d1 execute rodada --remote --command "UPDATE users SET is_admin = 1 WHERE username = 'tu_usuario'"
   ```

## Cómo funciona la seguridad

Cada petición pasa por estos controles en orden y se corta en el primero que falla:

| # | Control | Si falla |
|---|---|---|
| 1 | HTTPS (lo pone Cloudflare) | No hay conexión |
| 2 | Firebase App Check: la petición viene de la app oficial | 401 |
| 3 | Límite por IP (200/min) y por usuario (120/min; 10/min para publicar, comentar o escribir) | 429 |
| 4 | Token de Firebase: firma de Google, proyecto, caducidad | 401 |
| 5 | Usuario registrado y no baneado | 403 |
| 6 | Validación de los datos con Zod | 400 con el campo |
| 7 | Permisos: cuenta privada, bloqueos, autor del contenido, cargos del club | 403 o 404 |

Además: todas las consultas SQL usan parámetros, la fecha de nacimiento y el uid de Firebase nunca salen hacia otros usuarios, los ficheros se suben directamente a R2 con enlaces que caducan a los 5 minutos y se leen con enlaces que caducan en 1 hora.

**Cifrado**: todo el tráfico va por HTTPS. La app Android añadirá certificate pinning (opción B del documento de la fase 3). La API no necesita código extra para eso.

## Reglas de negocio importantes

- **Edad mínima 16 años**: la base de datos rechaza el registro (`UNDER_16`).
- **Etiquetas**: máximo 5 por usuario (`MAX_5_TAGS`).
- **Baneos**: el 1.º dura 15 días, el 2.º 30 días y el 3.º borra la cuenta y bloquea su cuenta de Google para siempre (`POST /v1/admin/users/{id}/ban`).
- **Cuentas privadas**: seguirlas crea una solicitud; al pasar a pública se aceptan las pendientes.
- **Feed**: publicaciones de los últimos 30 días de quien sigues.
- **Historias**: duran 24 h; la limpieza diaria (cron 03:30 UTC) borra las caducadas y sus ficheros.
- **Límites diarios por usuario**: 60 fotos y 20 historias.
