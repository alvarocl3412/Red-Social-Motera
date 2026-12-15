# Panel de administración (Windows)

App de escritorio para controlar las apps móviles: usuarios, ingresos de AdMob
y nuevas versiones en Google Play. De momento gestiona **MotoVerse**; para añadir
otra app basta con añadirla a `lib/apps/app_registry.dart`.

## Instalar en un PC

Descarga `PanelAdmin-x.y.z-setup.exe` de **Releases** en GitHub y ábrelo. No
necesita Flutter ni permisos de administrador. El instalador lo crea el flujo
`.github/workflows/panel-instalador.yml` (pestaña Actions → «Panel · crear
instalador de Windows» → Run workflow).

La primera vez, en **Ajustes**, pon las claves de ese PC. Se guardan cifradas
con la cuenta de Windows (DPAPI) en `%APPDATA%\com.rodada\panel_admin\claves.json`.

## Configuración (una sola vez)

### 1. API (usuarios)
1. Inventa una clave larga y guárdala en Cloudflare:
   `cd api` → `npx wrangler secret put ADMIN_PANEL_KEY`
2. Aplica la migración y despliega: `npm run db:migrate:remote` y `npm run deploy`.
3. Pon la misma clave en el panel → Ajustes → «Clave del panel».

Criterios: **en línea** = han usado la app en los últimos 5 minutos;
**activos** = en los últimos 15 días. La foto diaria de activos la guarda el cron
de las 03:30 UTC.

### 2. Google AdMob (ingresos)
1. En [Google Cloud](https://console.cloud.google.com) crea un proyecto (gratis, sin tarjeta).
2. Activa la **AdMob API**.
3. Pantalla de consentimiento OAuth: tipo «Externo», añade tu correo como
   usuario de prueba y luego **publícala** («En producción»). Si se queda en
   «Prueba», Google corta el acceso cada 7 días.
4. Credenciales → Crear → ID de cliente OAuth → **App de escritorio**.
5. En el panel → Ajustes: pega el ID y el secreto del cliente y pulsa
   «Conectar con Google» (con la cuenta de AdMob).

### 3. Google Play y GitHub (versiones)
1. En el mismo proyecto de Google Cloud activa la **Google Play Android
   Developer API** y crea una **cuenta de servicio** con una clave JSON.
2. En Play Console → Usuarios y permisos → invita el correo de la cuenta de
   servicio con permiso para **publicar versiones** de MotoVerse.
3. En GitHub → Settings → Secrets and variables → Actions, crea:
   - `PLAY_SERVICE_ACCOUNT_JSON`: el JSON de la cuenta de servicio
   - `UPLOAD_KEYSTORE_BASE64`: la clave de subida `.jks` en base64
     (`[Convert]::ToBase64String([IO.File]::ReadAllBytes("ruta.jks"))`)
   - `UPLOAD_KEYSTORE_PASSWORD`, `UPLOAD_KEY_ALIAS`, `UPLOAD_KEY_PASSWORD`
   - `GOOGLE_SERVICES_JSON_BASE64`: `app/android/app/google-services.json` en base64
4. Crea un token *fine-grained* de GitHub solo para este repositorio con
   «Actions: Read and write» y «Contents: Read-only», y ponlo en el panel →
   Ajustes.

La **primera** versión de la app hay que subirla a mano en Play Console. A
partir de ahí, «Actualizar aplicación» hace todo: cambia la versión, compila
el AAB en GitHub, lo sube como borrador con las notas, te lo enseña para que
lo revises y, al confirmar, lo envía a revisión. Google lo publica solo al
aprobarlo.

## Desarrollo

```powershell
flutter run -d windows
```

Para probar contra la API en local (`cd api; npx wrangler dev --port 8799 --var ADMIN_PANEL_KEY:clave`):

```powershell
flutter run -d windows --dart-define=PANEL_API_URL=http://localhost:8799 --dart-define=PANEL_DEV_KEY=clave
```
