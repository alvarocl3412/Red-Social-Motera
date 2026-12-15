# MotoVerse en Google Play: todo lo que hay que rellenar

Paquete: `com.rodada.rodada` · Versión: 1.0.0 (código 1) · AAB: `google-play/rodada-1.0.0+1.aab` (firmado con la clave de subida, no se sube a git).

Huella de la **clave de subida** (por si Play o Firebase la piden):
- SHA-1: `CB:BB:D8:21:A3:94:1C:C7:92:DC:57:EA:7A:BA:C7:C9:E2:95:FF:75`
- SHA-256: `01:19:EA:E9:18:10:24:BE:62:DD:84:A8:9C:C3:E1:FF:60:E8:66:2C:72:DE:31:43:33:65:4C:06:AE:15:53:17`

---

## 1. Ficha de la tienda

**Nombre de la app** (máx. 30): `MotoVerse: red social motera`

**Descripción breve** (máx. 80):
> Graba tus rutas en moto, genera vueltas con curvas y apúntate a quedadas.

**Descripción completa** (máx. 4000):

> MotoVerse es la red social de los moteros. Graba tus rutas, descubre carreteras de curvas, apúntate a quedadas cerca de ti y comparte cada rodada con tu gente.
>
> 🏍️ GRABA CADA RODADA
> Pulsa Iniciar y sal a rodar. MotoVerse registra el recorrido, los kilómetros, el tiempo, la velocidad media y la altitud, también con la pantalla apagada. Al terminar, guarda la ruta, asígnala a tu moto y compártela.
>
> 🔄 GENERA VUELTAS EN MOTO
> ¿No sabes por dónde ir? Elige la distancia y MotoVerse te propone una ruta circular desde donde estés, buscando carreteras con curvas. Ábrela en el mapa y sal.
>
> 📍 QUEDADAS CERCA DE TI
> Encuentra rutas en grupo a menos de 50 km, mira quién va y apúntate con un toque. Organiza tus propias quedadas y añádelas a tu calendario.
>
> 📸 HISTORIAS Y PUBLICACIONES
> Sube fotos y vídeos de tus salidas, comenta, da «me gusta» y sigue a otros moteros. Las historias desaparecen a las 24 horas.
>
> 🏁 CLUBES Y MENSAJES
> Únete a un club, habla con tu grupo y escribe por privado a otros moteros.
>
> 🔧 TU GARAJE
> Añade tus motos con fotos y lleva la cuenta de los kilómetros que hace cada una.
>
> 🏆 LOGROS
> Desbloquea logros según ruedas: kilómetros, rutas largas, salidas al amanecer, quedadas…
>
> TU PRIVACIDAD, BAJO CONTROL
> Elige si tu perfil es público o privado, bloquea y denuncia a quien no respete las normas y borra tu cuenta cuando quieras desde los ajustes.
>
> MotoVerse es gratis. Antes de generar una ruta verás un anuncio en vídeo corto.
>
> MotoVerse es para mayores de 16 años. Usa la app con responsabilidad: no la manejes mientras conduces.
>
> Mapas © colaboradores de OpenStreetMap.

**Categoría:** Mapas y navegación (alternativa: Social). Recomiendo **Social**, porque compite mejor como red social; elige una.
**Etiquetas:** moto, rutas, red social.
**Correo de contacto:** el de tu cuenta de desarrollador (Play lo muestra en público).
**Sitio web:** la URL donde publiques la web.
**Política de privacidad:** `https://<tu-web>/privacidad.html`

**Gráficos** (carpeta `google-play/graficos/`):
- Icono 512×512: `icono-512.png`
- Gráfico de funciones 1024×500: `feature-graphic.png`
- Capturas de teléfono 1080×1920: `captura-1.png` … `captura-6.png` (mínimo 2, máximo 8). Salen de las capturas de la web; tienen usuarios «test test». Antes de producción conviene repetirlas con contenido real.

---

## 2. Contenido de la app (Política > Contenido de la app)

### Política de privacidad
URL de `privacidad.html` publicada.

### Acceso a la app
«Todas o algunas funciones están restringidas» → crea una cuenta de prueba con correo y contraseña (no tu cuenta personal) y pon las credenciales para el revisor: «Escribe el correo indicado en la pantalla de inicio, pulsa continuar y escribe la contraseña».

### Anuncios
**Sí, la app contiene anuncios** (vídeo con recompensa de Google AdMob antes de generar ruta). En la ficha saldrá la etiqueta «Contiene anuncios».

Cuenta de comerciante: ya está declarada en Play Console. Los ingresos de AdMob se cobran desde la propia cuenta de AdMob (datos fiscales y bancarios allí); la de comerciante de Play sirve para cobrar ventas dentro de Play, por si algún día hay compras en la app.

### ID de publicidad
Política > Contenido de la app > **ID de publicidad**: «Sí, la app usa el ID de publicidad», finalidad **Publicidad o marketing**. El SDK de AdMob añade el permiso `com.google.android.gms.permission.AD_ID` al manifiesto.

### Clasificación de contenido (cuestionario IARC)
- Categoría: **Redes sociales / Comunicación** («Social o comunicación»).
- Violencia, sexo, lenguaje soez, drogas, juego, terror: **No**.
- ¿Los usuarios pueden interactuar o intercambiar contenido? **Sí** (chat, publicaciones, fotos y vídeos).
- ¿Se comparte la ubicación del usuario con otros? **Sí** (las rutas y quedadas se ven en el mapa).
- ¿Compras digitales? **No**.
- ¿Es un navegador web o buscador? **No**.
- Resultado esperado: PEGI 12 / USK 12 aprox. con avisos de «Interacción entre usuarios» y «Comparte la ubicación».

### Público objetivo
- Edades: marca solo **16-17** y **18 o más**.
- ¿Atrae a niños? **No**.
(En la app se pide la fecha de nacimiento y la API rechaza a menores de 16.)

### Seguridad de los datos
Preguntas generales:
- ¿Recoge o comparte datos de usuario? **Sí**.
- ¿Todos los datos se cifran en tránsito? **Sí** (HTTPS).
- ¿Ofreces una forma de pedir el borrado de datos? **Sí**.
- URL para borrar la cuenta: `https://<tu-web>/privacidad.html#borrar-cuenta`

Tipos de datos (todos **recogidos**, **no compartidos** con terceros: Firebase y Cloudflare son proveedores de servicio, no cuentan como «compartir»; ninguno es tratamiento efímero salvo lo indicado):

| Categoría | Tipo | ¿Obligatorio? | Finalidad |
|---|---|---|---|
| Ubicación | Ubicación precisa | Opcional | Funciones de la app |
| Ubicación | Ubicación aproximada | Opcional | Funciones de la app |
| Información personal | Nombre | Obligatorio | Funciones de la app, Gestión de la cuenta |
| Información personal | Dirección de correo | Obligatorio | Gestión de la cuenta |
| Información personal | ID de usuario | Obligatorio | Funciones de la app, Gestión de la cuenta, Prevención de fraude/seguridad |
| Información personal | Otra información (fecha de nacimiento, provincia, biografía) | Obligatorio | Funciones de la app, Gestión de la cuenta |
| Mensajes | Otros mensajes en la app | Opcional | Funciones de la app |
| Fotos y vídeos | Fotos | Opcional | Funciones de la app |
| Fotos y vídeos | Vídeos | Opcional | Funciones de la app |
| Actividad en apps | Otro contenido generado por el usuario (publicaciones, comentarios, rutas, valoraciones) | Opcional | Funciones de la app |
| Actividad en apps | Interacciones con la app (seguir, me gusta, apuntarse) | Opcional | Funciones de la app |
| Identificadores de dispositivo u otros | ID del dispositivo u otros (token de notificaciones y App Check) | Obligatorio | Funciones de la app, Prevención de fraude/seguridad |

**Datos que recoge AdMob** (márcalos como **recogidos y compartidos**, porque los recibe Google para los anuncios; todos obligatorios mientras haya anuncios):

| Categoría | Tipo | Finalidad |
|---|---|---|
| Identificadores de dispositivo u otros | ID del dispositivo u otros (ID de publicidad) | Publicidad o marketing, Analíticas, Prevención de fraude/seguridad |
| Ubicación | Ubicación aproximada (por la IP) | Publicidad o marketing, Analíticas, Prevención de fraude/seguridad |
| Actividad en apps | Interacciones con la app (con el anuncio) | Publicidad o marketing, Analíticas |
| Información y rendimiento de la app | Registros de fallos, Diagnósticos, Otros datos de rendimiento | Analíticas, Prevención de fraude/seguridad |

Así, en la fila de «Ubicación aproximada» de la tabla anterior, marca también **compartida** y añade esas finalidades. Fuente: [guía de Google para AdMob y la sección de seguridad de los datos](https://developers.google.com/admob/android/privacy/play-data-disclosure).

**No** se recoge: información financiera, salud, contactos, calendario (solo se escribe en el móvil), audio suelto (el micrófono solo se usa dentro de los vídeos) ni historial web. MotoVerse no usa Analytics ni Crashlytics: los diagnósticos de arriba son solo los de AdMob.

### Permisos y declaraciones especiales
- **Servicio en primer plano de ubicación** (`FOREGROUND_SERVICE_LOCATION`): Play pide declararlo. Tipo: «Ubicación». Descripción (dos usos, los dos iniciados por el usuario):
  > «1) Grabar la ruta en moto que el usuario inicia pulsando Iniciar, con la pantalla apagada, mostrando una notificación permanente hasta que pulsa Terminar. 2) Ubicación en directo en una quedada: con la quedada iniciada por su organizador, el usuario apuntado pulsa «Compartir mi ubicación» y su posición se envía cada 10 segundos solo a los demás apuntados, también con la pantalla apagada, con una notificación permanente («MotoVerse está compartiendo tu ubicación») hasta que pulsa «Dejar de compartir» o el organizador finaliza la quedada.»

  Pide un **vídeo** corto (YouTube oculto vale) grabando la pantalla. Que salgan los dos usos: Grabar → Iniciar → bloquear el móvil → se ve la notificación → Terminar; y Quedada de hoy → Iniciar quedada → Ver mapa → Compartir mi ubicación → aviso → bloquear el móvil → notificación → Dejar de compartir.
- No se usa ubicación en segundo plano (`ACCESS_BACKGROUND_LOCATION`), así que no hace falta esa declaración.
- App financiera, de salud, gubernamental, de noticias, VPN: **No** a todo.

---

## 3. Prueba cerrada (obligatoria para cuentas personales nuevas)

1. Pruebas > Prueba cerrada > crea el canal (por ejemplo «Probadores») y sube el AAB.
2. Al subirlo, acepta **Firma de apps de Google Play** (Play guarda la clave de firma; la tuya queda como clave de subida).
3. Añade una lista de correos con **al menos 12 probadores** (cuentas de Google). Comparte el enlace de inscripción.
4. Los 12 tienen que estar inscritos **14 días seguidos**. Pídeles que abran la app algún día y dejen comentarios: Google pregunta por ello al pedir el acceso a producción.
5. Pasados los 14 días: Panel > «Solicitar acceso a producción» y responde el cuestionario.

## 4. Firebase, cuando Play firme la app

Cuando subas el primer AAB: Play Console > Configuración > **Integridad de la app** > Firma de apps. Copia el **SHA-1 y SHA-256 de la «clave de firma de apps»** y añádelos en Firebase: consola > proyecto **rodada-moto** > Configuración del proyecto > app Android `com.rodada.rodada` > «Añadir huella digital». Añade también los de la clave de subida (arriba).

Sin esto, **Google Sign-In y Play Integrity (App Check) fallarán** en la app instalada desde Play. Además, en Firebase > App Check > app Android, comprueba que el proveedor **Play Integrity** está registrado, y en Play Console > Integridad de la app vincula el proyecto de Google Cloud de Firebase.

Si me pasas las huellas, las añado yo desde aquí.
