# Horario 2º DAM

TaskDAM es una app Flutter para Web y Android con autenticación y almacenamiento en Supabase. Incluye clases compartidas, horarios, tareas, exámenes, recordatorios, historial y sincronización opcional con Google Calendar. `firebase.json` se conserva únicamente para publicar la web en Firebase Hosting; Firebase Auth y Firestore ya no forman parte del backend de la app.

## Configurar Supabase

1. Crea un proyecto en [Supabase](https://supabase.com/dashboard).
2. En **SQL Editor**, ejecuta el contenido de [`supabase/schema.sql`](supabase/schema.sql). El esquema crea las tablas de clases, membresías, tareas y recordatorios, además de activar RLS y las funciones de crear/unirse a clases.
3. En **Authentication > Providers**, habilita **Email** y **Google**.
4. En **Authentication > URL Configuration**, configura la URL de publicación como **Site URL** y añade a **Redirect URLs**:
   - `http://localhost:8000`
   - `http://localhost:8000/**`
   - `https://dev-trianald.github.io`
   - `https://dev-trianald.github.io/horario/**`
   - `https://horario-eba89.web.app`
   - `https://horario-eba89.web.app/**` si se publica en Firebase Hosting.
   - `io.supabase.taskdam://login-callback` para recuperación de contraseña en Android/iOS.
5. Para Google, crea o reutiliza un cliente OAuth web en [Google Cloud Console](https://console.cloud.google.com/). Añade como URI de redirección autorizada `https://YOUR_PROJECT_REF.supabase.co/auth/v1/callback` y como origen JavaScript el dominio web publicado. Configura ese cliente y su secreto en **Authentication > Providers > Google** de Supabase. Usa el ID de cliente en `web/index.html` y en `GOOGLE_WEB_CLIENT_ID`; no publiques el secreto.
6. Copia la **Project URL** y la clave pública (**Publishable key**; en proyectos antiguos, la clave `anon`) desde **Project Settings > API**. Nunca uses la `service_role`/secret key dentro de Flutter.

Ejecutar en local:

```sh
flutter pub get
flutter run -d chrome \
  --dart-define=SUPABASE_URL=https://YOUR_PROJECT_REF.supabase.co \
  --dart-define=SUPABASE_PUBLISHABLE_KEY=YOUR_PUBLIC_KEY \
  --dart-define=GOOGLE_WEB_CLIENT_ID=YOUR_GOOGLE_WEB_CLIENT_ID
```

La clave pública se puede incluir en el cliente; la seguridad de los datos depende de las políticas RLS del esquema. El inicio de sesión móvil con Google usa el cliente OAuth configurado en Google Cloud y sus credenciales Android/iOS. Para producción, configura SMTP en Supabase Auth para enviar confirmaciones y recuperación de contraseña.

La recuperación de contraseña se inicia desde **He olvidado mi contraseña**. El enlace vuelve a la app, donde el usuario puede guardar una contraseña nueva. Los usuarios que se registren con correo pueden necesitar confirmar su dirección según la configuración de Supabase.

## Migrar usuarios y datos desde Firebase

El importador de [`supabase/migrate_from_firebase.mjs`](supabase/migrate_from_firebase.mjs) copia usuarios de Firebase Auth, clases y membresías, horarios personales, tareas y recordatorios. Conserva los IDs de documentos de clases/tareas y guarda el UID de Firebase en los metadatos de cada usuario migrado. Ejecuta primero una copia de seguridad de Firestore y Auth.

1. Instala Node.js 20 o posterior. Descarga una clave de servicio de Firebase Admin SDK y guárdala localmente como `supabase/migration/firebase-service-account.json` (esta ruta está ignorada por Git).
2. Configura en tu terminal `FIREBASE_SERVICE_ACCOUNT`, `SUPABASE_URL` y `SUPABASE_SERVICE_ROLE_KEY`. La clave de servicio de Supabase solo se usa localmente para esta importación; no la pegues en Dart, GitHub Pages ni la app.
3. Instala las dependencias de migración y valida el alcance sin escribir datos:

   ```sh
   npm --prefix supabase install
   FIREBASE_SERVICE_ACCOUNT=migration/firebase-service-account.json \
     SUPABASE_URL=https://YOUR_PROJECT_REF.supabase.co \
     SUPABASE_SERVICE_ROLE_KEY=YOUR_SUPABASE_SERVICE_ROLE_KEY \
     npm --prefix supabase run migrate:firebase
   ```

4. Revisa los totales del modo simulación. Cuando hayas verificado que el proyecto destino es correcto, repite el comando añadiendo `-- --apply`:

   ```sh
   FIREBASE_SERVICE_ACCOUNT=migration/firebase-service-account.json \
     SUPABASE_URL=https://YOUR_PROJECT_REF.supabase.co \
     SUPABASE_SERVICE_ROLE_KEY=YOUR_SUPABASE_SERVICE_ROLE_KEY \
     npm --prefix supabase run migrate:firebase -- --apply
   ```

El importador no copia contraseñas: las contraseñas de Firebase no se pueden trasladar directamente a Supabase de forma segura. Las cuentas se crean con el mismo correo y estado de verificación, pero las personas tendrán que iniciar sesión con Google o restablecer su contraseña desde la app. Configura primero Google y el envío SMTP de recuperación. No desactives ni borres Firebase hasta comprobar cuentas y datos en Supabase.

## Publicar Web y Android

La web puede publicarse en GitHub Pages mediante `.github/workflows/deploy-web.yml` o en Firebase Hosting. Hosting es solo el servidor de archivos estáticos; la app habla directamente con Supabase.

Para GitHub Actions, añade en **Settings > Secrets and variables > Actions > Variables**:

- `SUPABASE_URL`
- `SUPABASE_PUBLISHABLE_KEY`
- `GOOGLE_WEB_CLIENT_ID`

Después, el workflow puede compilar la app con la configuración del proyecto Supabase. Para Firebase Hosting:

```sh
flutter build web \
  --dart-define=SUPABASE_URL=https://YOUR_PROJECT_REF.supabase.co \
  --dart-define=SUPABASE_PUBLISHABLE_KEY=YOUR_PUBLIC_KEY \
  --dart-define=GOOGLE_WEB_CLIENT_ID=YOUR_GOOGLE_WEB_CLIENT_ID
firebase deploy --only hosting --project horario-eba89
```

Para compilar Android:

```sh
flutter build apk --release \
  --dart-define=SUPABASE_URL=https://YOUR_PROJECT_REF.supabase.co \
  --dart-define=SUPABASE_PUBLISHABLE_KEY=YOUR_PUBLIC_KEY \
  --dart-define=GOOGLE_WEB_CLIENT_ID=YOUR_GOOGLE_WEB_CLIENT_ID
```

El APK se genera en `build/app/outputs/flutter-apk/app-release.apk`. En Linux se puede compilar y usar la app mediante Supabase; iOS requiere macOS y Xcode.

En Android, cada actualización que se publique en la rama `migracion` se adjunta a un lanzamiento de GitHub. La app comprueba ese lanzamiento al abrirse y ofrece descargar e instalar la nueva APK. Android siempre muestra su confirmación de instalación y puede pedir permiso para instalar apps desde TaskDAM. Para que las actualizaciones se puedan instalar encima de la versión existente, todas las APK deben firmarse con el mismo keystore: configura `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEYSTORE_ALIAS` y `ANDROID_KEY_PASSWORD` como secretos de GitHub Actions. Si ya hay una APK instalada con otra firma, habrá que desinstalarla e instalar una vez la versión firmada con el keystore estable.

## Google Calendar

Google Calendar es independiente del backend. La app solo solicita el permiso `calendar.events` cuando la persona conecta Calendar desde Ajustes, verifica que el correo coincida con la cuenta de Supabase y conserva el token en memoria. Tras recargar puede ser necesario volver a conectar. Los recordatorios sin fecha no se exportan.

1. En [Google Cloud Console](https://console.cloud.google.com/), habilita **Google Calendar API** y configura la pantalla de consentimiento.
2. Usa el cliente OAuth web configurado arriba en `web/index.html` y añade el dominio publicado como origen JavaScript autorizado.
3. Si la app solicita verificación de Google para ofrecer Calendar a usuarios externos, completa los pasos de marca y permisos en Google Auth Platform. La política de privacidad está en [`web/pages/privacidad.html`](web/pages/privacidad.html).

## Funcionalidad

- Al crear una clase se puede iniciar un horario desde cero o copiar asignaturas y franjas de otro horario.
- Cada usuario mantiene su propio horario para las clases a las que pertenece.
- El resumen compacto de productividad está disponible en «Mis clases» y, en la vista web de escritorio, también al abrir una clase. Al pulsarlo se abre una sección con el progreso, el estado de las tareas y un gráfico de vencimientos de los próximos siete días; en escritorio se distribuye en dos columnas para evitar el desplazamiento vertical.
- Las tareas y exámenes se pueden editar, completar desde su lista o desde el detalle de un día del calendario, reabrir desde el historial y sincronizar como eventos de día completo en Google Calendar.
- Los recordatorios se pueden editar, completar y consultar en el historial.
- Cuando hay conexión, clases, horarios, tareas y recordatorios se guardan también en el dispositivo. Sin conexión se pueden consultar los datos guardados y crear, editar, completar o borrar tareas y recordatorios; los cambios se sincronizan al volver a conectar. Si el mismo elemento cambió en el servidor, la app pregunta qué versión conservar. El horario se puede consultar sin conexión, pero su edición offline aún no está disponible. Los cambios offline no se exportan automáticamente a Google Calendar.
- En Android puedes añadir desde el selector de widgets de la pantalla de inicio un resumen de la próxima actividad, el horario semanal completo, la lista de tareas pendientes de los próximos siete días o un widget combinado que permite deslizar entre horario y actividades. Se refrescan al abrir o sincronizar TaskDAM y periódicamente; requieren abrir la app y cargar datos al menos una vez.
- La selección del tema se guarda localmente en el dispositivo.
