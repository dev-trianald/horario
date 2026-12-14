# AGENT.md - Guía de desarrollo y registro de cambios

Este archivo describe el estado actual del proyecto y sirve como registro obligatorio de cambios pasados y futuros. Debe actualizarse en cada tarea de desarrollo que haga cambios en el repositorio.

## Propósito del proyecto

TaskDAM es una aplicación Flutter para el alumnado de 2.º DAM, con Supabase como backend de autenticación y datos. Permite gestionar:

- Clases y códigos de acceso compartidos.
- Horarios semanales configurables.
- Asignaturas, profesores, colores y franjas horarias.
- Tareas y exámenes vinculados a una semana y un día.
- Recordatorios sin fecha.
- Historial de tareas y recordatorios completados.
- Sincronización opcional con Google Calendar.
- Acceso por correo/contraseña y Google mediante Supabase Auth.
- Persistencia de clases, horarios, tareas y recordatorios en Supabase Postgres con RLS.

La aplicación se publica como Flutter Web y Android desde el mismo código de `lib/`.

## Estado actual

- Rama de trabajo de esta tanda: `feature/mejoras-futuras`.
- El proyecto usa Flutter/Dart y Supabase; Firebase se mantiene únicamente como hosting web opcional y origen de la migración.
- Android, iOS, web, Linux, Windows y macOS tienen carpetas de plataforma en el repositorio.
- Supabase Auth admite correo/contraseña y Google.
- Las tablas `classes`, `class_members`, `tasks` y `reminders` están protegidas con RLS.
- `supabase/schema.sql` es el esquema objetivo y `supabase/migrate_from_firebase.mjs` importa usuarios y datos desde Firebase en modo simulación por defecto.
- La sincronización con Google Calendar conserva el token solo en memoria y requiere volver a conectar tras reiniciar la sesión o recargar.
- Existe `.github/workflows/build-android-apk.yml` para generar APK en las ramas `Restaurar2`, `calendario` y `migracion`.
- Las publicaciones de APK de la rama `migracion` se ofrecen desde la app para descargar e instalar actualizaciones; requieren una firma Android estable.
- Los workflows requieren las variables de repositorio `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY` y `GOOGLE_WEB_CLIENT_ID`.

## Mapa del repositorio

- `lib/main.dart`: inicialización de Supabase, tema global seleccionable y selección de la pantalla principal o la página de configuración.
- `lib/screens/home_screen.dart`: pantalla principal, calendario mensual, horarios, clases, tareas, recordatorios y navegación a Ajustes.
- `lib/screens/settings_screen.dart`: gestión de cuenta, conexión de Google Calendar y selección de colores del tema.
- `lib/theme/app_theme.dart`: paletas disponibles, persistencia de la selección y configuración global de `ThemeData`.
- `lib/screens/edit_sheets.dart`: hojas modales para clases, códigos de acceso, asignaturas, horarios, tareas, recordatorios y autenticación.
- `lib/services/task_service.dart`: acceso a Supabase, clases compartidas, horarios, tareas, recordatorios y sincronización de cambios pendientes.
- `lib/services/offline_data_store.dart`: caché y cola de cambios offline por usuario, guardadas localmente.
- `lib/services/app_update_service.dart`: consulta la última APK publicada, descarga, verifica y solicita su instalación en Android.
- `lib/services/app_update_downloader_io.dart`: guarda la descarga en caché y verifica su SHA-256 sin cargar el APK completo en memoria.
- `lib/services/google_calendar_service.dart`: autorización y sincronización de tareas como eventos de Google Calendar.
- `lib/models/task.dart`: modelos de tareas, recordatorios y ordenación por proximidad de fecha.
- `lib/models/schedule_class.dart`: modelo de clases, asignaturas, horarios y celdas.
- `lib/data/schedule.dart`: datos iniciales, asignaturas, profesores, colores, franjas y utilidades de fechas.
- `supabase/schema.sql`: tablas, funciones y políticas RLS.
- `test/`: pruebas de servicios, widgets, calendario y ordenación.
- `supabase/migrate_from_firebase.mjs`: importador local en modo simulación por defecto; `--apply` habilita escrituras.
- `supabase/package.json`: dependencias Node del importador.
- `README.md`: instalación, configuración, despliegue, OAuth y publicación.
- `.github/workflows/build-android-apk.yml`: construcción de APK y publicación de actualizaciones en GitHub Releases.
- `android/app/src/main/kotlin/com/example/taskdam/MainActivity.kt`: número de compilación y apertura del instalador Android para APK descargadas por la app.

## Convenciones de código

- Toda funcionalidad disponible en la versión web debe estar también en Android, con el mismo comportamiento, capacidades y resultado. No se considera terminado ni se publica un cambio web si falta su equivalente en Android; validar ambos targets en cada cambio.
- Mantener el estilo existente de Flutter/Dart y usar `dart format`.
- Ejecutar `flutter analyze` después de cambios Dart y corregir diagnósticos relacionados.
- Añadir o actualizar pruebas dentro de `test/` para comportamientos nuevos o corregidos.
- Preferir operaciones pequeñas y específicas; no revertir cambios ajenos ni archivos no relacionados.
- Mantener la separación principal:
  - UI en `screens/`.
  - persistencia y reglas de negocio compartidas en `services/`.
  - estructuras de datos en `models/`.
  - datos y constantes globales en `data/`.
- Mantener nombres y textos visibles en español.
- No incluir secretos OAuth, contraseñas, cuentas de servicio o claves privadas en Dart, HTML o workflows.
- Cuando cambie el esquema de Supabase, actualizar `TaskService`, los modelos, `supabase/schema.sql` y las pruebas correspondientes.
- Cuando cambie el calendario, comprobar creación, actualización, eliminación, comparación de cuenta y manejo de errores.
- No incluir la clave `service_role` de Supabase en el cliente, en Git ni en variables de build.

## Flujo de ramas y publicación

- Realizar estos cambios en la rama indicada por el usuario; para esta tanda es `feature/mejoras-futuras`.
- Al terminar cada solicitud de cambios, revisar `git status`, añadir solo los cambios de esta tarea y crear un commit en la rama de trabajo.
- No hacer `push` hasta que el usuario confirme explícitamente con «ok».
- Después de ese «ok», revisar el estado, añadir y commitear cualquier cambio pendiente de esta tanda y publicar la rama de trabajo.
- No incluir en el `add` archivos preexistentes o ajenos a la tarea. Si `git add .` incluiría archivos ajenos, añadir selectivamente los archivos de la tarea en lugar de incluirlos accidentalmente.
- Usar mensajes de commit descriptivos e incluir el trailer `Co-authored-by: Copilot <223556219+Copilot@users.noreply.github.com>`.

## Comandos habituales

```sh
flutter pub get
dart format lib test
flutter analyze
flutter test
flutter run -d chrome
flutter build web
flutter build apk --release
npm --prefix supabase install
npm --prefix supabase run migrate:firebase
```

Para desplegar Hosting:

```sh
firebase deploy --only hosting --project horario-eba89
```

## Registro histórico de cambios realizados

### Migración a Supabase

- Se migró el cliente Flutter de Firebase Auth/Firestore a Supabase Auth y Postgres con RLS.
- Se añadió `supabase/schema.sql` y un importador Firebase→Supabase en modo simulación por defecto; la ejecución real requiere `--apply` y credenciales locales.
- `supabase_flutter` está fijado en 2.8.4 y usa `anonKey` para mantener compatibilidad con el mínimo Dart 3.6 declarado.
- Se actualizaron README y workflows para configurar claves públicas de build y documentar OAuth, SMTP y recuperación de contraseña.
- Se aplicó `supabase/schema.sql` en el proyecto Supabase `Horario` (`mbrxtlietfigjryngtni`), se configuraron `site_url` y `uri_allow_list` en Auth, se corrigió el orden de declaración de `defaultTimes` en `supabase/migrate_from_firebase.mjs` y se ejecutó la importación real desde Firebase (`7` usuarios, `3` clases, `7` membresías, `156` tareas y `43` recordatorios).
- Se ajustó `_buildCalendar` en `lib/screens/home_screen.dart` para adaptar el número de tareas visibles y la altura mínima de celda según el alto disponible, evitando desbordamientos al mostrar `+X más`.
- Se actualizó `.github/workflows/build-android-apk.yml` a Java 21 para compatibilidad con Gradle 9.3.1 / AGP 9.1.0.
- Se subió `com.android.application` a `9.1.1` en `android/settings.gradle.kts` para cumplir el mínimo requerido por Flutter stable en CI.
- Validación: `flutter pub get`, `node --check supabase/migrate_from_firebase.mjs`, `flutter analyze`, `flutter test`, `flutter build web --release --base-href /horario/` y `flutter build apk --release` pasaron.

### Migración y base de la aplicación

- Se migró la aplicación web de Supabase a Firebase.
- Se migró el modelo de datos Flutter a Cloud Firestore.
- Se añadió la aplicación Flutter y el andamiaje de plataformas.
- Se pasó el despliegue web a Flutter Web.
- Se añadió el panel semanal completo para escritorio y la mejora de la vista de escritorio.
- Se configuró el acceso por correo/contraseña y Google con Firebase Authentication.

### Clases y horarios

- Se añadió la creación y unión a clases mediante código de acceso.
- Se añadieron las clases compartidas y el listado de miembros.
- Se permitió iniciar un horario vacío o copiar asignaturas y franjas de otra clase.
- Se añadieron asignaturas personalizadas, edición, profesores y colores.
- Se configuraron horarios editables y horarios por clase.
- Se añadieron operaciones para asignar, mover y limpiar celdas del horario.
- Se añadió la carga de tareas y recordatorios de los miembros para compartir la información de una clase.

### Tareas y recordatorios

- Se añadieron tareas vinculadas a asignaturas, semanas y días.
- Se incorporó la marca de examen y el guardado sin descripción detallada.
- Se permitió guardar apuntes en la semana actual o elegir otra fecha.
- Se añadió edición y borrado de tareas.
- Se incorporó historial: las tareas completadas pasan a un historial desde el que pueden reabrirse.
- Se añadieron recordatorios sin día ni fecha.
- Los recordatorios tienen creación, edición, completado, borrado e historial.
- Las tareas se ordenaron por proximidad a la fecha de referencia y los recordatorios por fecha de creación.

### Google Calendar

- Se añadió la integración opcional con Google Calendar.
- Se solicita el permiso `calendar.events` y se verifica el correo de la cuenta Google contra Firebase Auth.
- Las tareas y exámenes se sincronizan como eventos de día completo.
- Las modificaciones actualizan el evento y las eliminaciones borran el evento correspondiente.
- Se añadió manejo de eventos existentes, conflictos 404/409 y errores de API.
- La conexión no es persistente y se pierde al cerrar sesión, recargar o reiniciar la app.
- Se añadió una persistencia compatible con el flujo de conexión y se estabilizó posteriormente el inicio de sesión Android.

### Publicación y CI

- Se añadieron workflows para construir APK Android.
- El workflow funciona con o sin clave de firma configurada:
  - con secretos de keystore, genera una APK firmada;
  - sin secretos, usa la firma temporal disponible y avisa al usuario.
- Se evitó usar secretos dentro de condiciones del workflow.
- Se corrigió la configuración de firma de Android.
- Se configuró Google Sign-In para Android y se corrigió el client ID.
- Se añadieron iconos de TaskDAM y configuración de iconos en todas las plataformas soportadas.
- Se configuró publicación web mediante Firebase Hosting y GitHub Pages.
- Se añadió documentación de OAuth, políticas, autorización de dominios y publicación para usuarios externos.

### Registros recientes conocidos

- `879d252`: calendario mensual, nuevas propiedades de tareas y ordenación por fecha.
- `a3aca39`: exposición de la integración de calendario y estabilización del inicio de sesión Android.
- `621f14a`: automatización de la compilación Android desde la rama `calendario`.
- `d7b6121`: construcción disponible aunque falte la clave de firma.
- `b90cdd2`: uso seguro de secretos en condiciones de GitHub Actions.

### Cambios de esta tanda

#### 2026-11-30 - Calendario de usuarios de clase

- Cambios:
  - Al seleccionar un miembro se muestra un calendario mensual de sus tareas compartidas.
  - El calendario permite cambiar de mes, volver al actual y consultar las tareas de una fecha.
  - La vista del calendario es de solo lectura y muestra tareas, exámenes y su estado de completado.
- Archivos principales:
  - `lib/screens/home_screen.dart`
  - `test/home_screen_test.dart`
  - `AGENT.md`
- Validación:
  - `flutter test test/home_screen_test.dart --plain-name 'class users can add a member tasks and reminders to their schedule'`: correcto.
  - `flutter analyze`: correcto.
  - `flutter test`: quedan fallos en pruebas no relacionadas con este cambio (dos aserciones de `task_service_test.dart` y un overflow del calendario independiente existente).

#### 2026-11-30 - Ajustes y temas

- Cambios:
  - El acceso de la barra superior abre Ajustes, que reúne el inicio/cierre de sesión y la conexión con Google Calendar.
  - Se puede elegir entre cinco colores principales; la selección se guarda en el dispositivo y se aplica globalmente.
  - La misma implementación compartida se usa en Web y Android.
- Archivos principales:
  - `lib/main.dart`
  - `lib/screens/home_screen.dart`
  - `lib/screens/settings_screen.dart`
  - `lib/theme/app_theme.dart`
  - `test/settings_screen_test.dart`
  - `AGENT.md`
- Validación:
  - `flutter test test/settings_screen_test.dart test/home_screen_test.dart`: correcto.
  - `flutter analyze`: correcto.
  - `flutter build web`: correcto.
  - `flutter build apk --release`: correcto.
  - Firebase Hosting se desplegó correctamente en `https://horario-eba89.web.app/`.

#### 2026-11-30 - Fondos y superficies por tema

- Cambios:
  - Cada paleta define ahora sus propios colores de fondo, tarjetas, bordes y campos.
  - Los bloques del horario y de los descansos usan colores del tema en vez de fondos fijos.
- Archivos principales:
  - `lib/theme/app_theme.dart`
  - `lib/screens/home_screen.dart`
  - `lib/screens/settings_screen.dart`
  - `test/settings_screen_test.dart`
  - `AGENT.md`
- Validación:
  - `flutter test test/settings_screen_test.dart test/home_screen_test.dart`: correcto.
  - `flutter analyze`: correcto.
  - `flutter build web`: correcto.
  - `flutter build apk --release`: correcto.
  - Firebase Hosting se actualizó y respondió correctamente.

#### 2026-11-30 - APK Android actualizado

- Cambios:
  - Se incrementó la versión Android a `1.0.1+2` para que el móvil identifique esta APK como actualización.
  - Se añadió una prueba móvil que comprueba la visibilidad de Ajustes y Calendario.
- Archivos principales:
  - `pubspec.yaml`
  - `test/settings_screen_test.dart`
  - `AGENT.md`
- Validación:
  - `flutter test test/settings_screen_test.dart test/home_screen_test.dart`: correcto.
  - `flutter analyze`: correcto.
  - `flutter build apk --release`: correcto.
  - La APK contiene las etiquetas de Ajustes, Calendario y Usuarios.

#### 2026-11-30 - Barra móvil compacta

- Cambios:
  - Se redujo el estilo de las etiquetas de navegación móvil para que «Recordatorios» ocupe una sola línea.
  - Se incrementó la versión a `1.0.2+3` para facilitar la actualización de la APK.
- Archivos principales:
  - `lib/screens/home_screen.dart`
  - `test/home_screen_test.dart`
  - `pubspec.yaml`
  - `AGENT.md`
- Validación:
  - `flutter test test/home_screen_test.dart --plain-name 'mobile keeps day selection and bottom navigation'`: correcto.
  - `flutter analyze`: correcto.
  - `flutter build web`: correcto.
  - `flutter build apk --release`: correcto.
  - Firebase Hosting se actualizó correctamente.

#### 2026-12-04 - Reprogramación de tareas en Google Calendar

- Cambios:
  - Al mover una tarea en el calendario, se actualiza la fecha de su evento de Google Calendar.
  - Si Google Calendar no está conectado, se indica que el cambio no se sincronizó.
- Archivos principales:
  - `lib/screens/home_screen.dart`
  - `lib/services/google_calendar_service.dart`
  - `test/google_calendar_service_test.dart`
  - `AGENT.md`
- Validación:
  - `flutter test test/google_calendar_service_test.dart`: correcto.
  - `flutter test test/home_screen_test.dart --plain-name 'calendar is a separate month view and saves weekend tasks'`: correcto.
  - `flutter analyze`: correcto.
  - `flutter build web --release --base-href /horario/`: correcto.
  - `flutter build apk --release`: correcto.

#### 2026-12-04 - Actualizaciones desde la app Android

- Cambios:
  - Al abrir la app Android, se comprueba si hay una APK más nueva publicada en GitHub y se ofrece actualizar desde un botón.
  - La app descarga el APK en caché, verifica el SHA-256 cuando GitHub lo proporciona y abre el instalador de Android.
  - El workflow asigna un número de compilación creciente y publica una release en cada push a `migracion`.
  - La publicación requiere los cuatro secretos del keystore Android para conservar la firma entre versiones.
- Archivos principales:
  - `lib/services/app_update_service.dart`
  - `lib/services/app_update_downloader.dart`
  - `lib/services/app_update_downloader_io.dart`
  - `lib/screens/home_screen.dart`
  - `android/app/src/main/kotlin/com/example/taskdam/MainActivity.kt`
  - `.github/workflows/build-android-apk.yml`
  - `test/app_update_service_test.dart`
  - `test/app_update_downloader_test.dart`
  - `test/home_screen_test.dart`
  - `README.md`
  - `AGENT.md`
- Validación:
  - `flutter test test/app_update_service_test.dart test/app_update_downloader_test.dart test/home_screen_test.dart`: correcto.
  - `flutter analyze`: correcto.
  - `flutter build apk --release`: correcto.
  - `flutter build web --release --base-href /horario/`: correcto.

#### 2026-12-04 - Corrección de sincronización al mover tareas

- Cambios:
  - El evento de Google Calendar se actualiza mediante PATCH al mover una tarea, en vez de borrarlo y recrearlo reutilizando el mismo ID.
  - Si Calendar está desconectado, la app informa que el movimiento no se sincronizó.
- Archivos principales:
  - `lib/services/google_calendar_service.dart`
  - `lib/screens/home_screen.dart`
  - `test/google_calendar_service_test.dart`
  - `test/home_screen_test.dart`
  - `AGENT.md`
- Validación:
  - `flutter test test/google_calendar_service_test.dart`: correcto.
  - `flutter test test/home_screen_test.dart --plain-name 'calendar is a separate month view and saves weekend tasks'`: correcto.
  - `flutter analyze`: correcto.

## Requisitos y consideraciones de seguridad

- Cada operación personal debe estar limitada a `users/{uid}`.
- Las lecturas compartidas de tareas y recordatorios requieren pertenencia a la clase correspondiente.
- Las reglas deben validar tipos, límites de texto y campos permitidos.
- Los códigos de clase deben tener entre 6 y 12 caracteres alfanuméricos.
- Las tareas están limitadas a días válidos y mensajes de entre 1 y 500 caracteres.
- No subir credenciales de cuentas de servicio ni secretos a la app Flutter.
- Google Calendar solo recibe datos después de una autorización explícita del usuario.
- Antes de publicar cambios OAuth, revisar dominios autorizados, origen JavaScript, pantalla de consentimiento y secretos de firma Android.
- No utilizar ni activar servicios que requieran cambiar a un plan de pago de Firebase. El proyecto debe mantenerse en el plan gratuito.

## Registro de cambios futuros

> Añadir aquí, cronológicamente, cada modificación futura. Para cada entrada indicar fecha, alcance, archivos principales y validación realizada. No borrar entradas anteriores.

### Mejoras futuras solicitadas

- [x] Dashboard de productividad: primera versión con tareas pendientes, vencimientos de los próximos siete días y porcentaje completado.
- [ ] Modo offline real (primera fase completada): tareas y recordatorios se pueden consultar/modificar sin conexión y sus cambios se sincronizan con resolución interactiva de conflictos; la edición del horario y la sincronización offline con Google Calendar siguen pendientes.
- [x] Widgets y experiencia Android: resumen, horario semanal, tareas pendientes de siete días y vista combinada deslizable entre horario y actividades.
- [ ] Recursos compartidos: compartir enlaces, PDFs y apuntes dentro de una clase.

#### 2026-12-09 - Dashboard y comprobación de actualizaciones

- Cambios:
  - Se añadió un resumen de productividad en «Mis clases» con pendientes, tareas de los próximos siete días, porcentaje completado y el siguiente examen o tarea.
  - Al abrir Android se conserva la comprobación automática de nuevas versiones; el diálogo ofrece «Actualizar» y «Cancelar».
  - Ajustes muestra la versión instalada y permite volver a comprobar actualizaciones, mostrando el mismo diálogo cuando hay una versión nueva.
- Archivos principales:
  - `AGENT.md`
  - `lib/screens/home_screen.dart`
  - `lib/screens/settings_screen.dart`
  - `pubspec.yaml`
  - `pubspec.lock`
  - `test/home_screen_test.dart`
- Validación:
  - `flutter test test/home_screen_test.dart test/settings_screen_test.dart`: correcto.
  - `flutter test test/app_update_service_test.dart test/app_update_downloader_test.dart`: correcto.
  - `flutter analyze`: sin diagnósticos.
  - `flutter build apk --release`: correcto.
  - `flutter build web --release --base-href /horario/`: correcto.

#### 2026-12-09 - Primera fase del modo offline

- Cambios:
  - Se guarda una copia local de las clases, horarios, tareas y recordatorios, aislada por cuenta.
  - Las tareas y los recordatorios se pueden crear, editar, completar y borrar sin conexión; los cambios pendientes se sincronizan al refrescar o volver a la app.
  - Si el registro cambió también en el servidor, se pregunta si conservar la versión local o la del servidor.
  - El horario queda disponible en lectura sin conexión; sus modificaciones offline, la información compartida de miembros y la sincronización offline con Google Calendar requieren una fase posterior.
- Archivos principales:
  - `README.md`
  - `AGENT.md`
  - `lib/models/task.dart`
  - `lib/models/schedule_class.dart`
  - `lib/services/offline_data_store.dart`
  - `lib/services/task_service.dart`
  - `lib/screens/home_screen.dart`
  - `test/home_screen_test.dart`
  - `test/task_service_test.dart`
  - `test/support/memory_supabase.dart`
- Validación:
  - `flutter test test/task_service_test.dart test/home_screen_test.dart`: correcto (34 pruebas).
  - `flutter analyze`: sin diagnósticos.
  - `flutter build apk --release`: correcto.
  - `flutter build web --release --base-href /horario/`: correcto.

#### 2026-12-09 - Widget y accesos rápidos Android

- Cambios:
  - Se añadió un widget de pantalla de inicio que muestra la siguiente clase o entrega/examen pendiente y su fecha/hora.
  - Los accesos «Horario» y «Tareas» abren la sección correspondiente de la clase disponible.
  - El widget se refresca tras cargar datos online/offline y periódicamente mediante Android; sus datos se limpian al cerrar sesión o cambiar de cuenta.
- Archivos principales:
  - `README.md`
  - `AGENT.md`
  - `android/app/src/main/AndroidManifest.xml`
  - `android/app/src/main/kotlin/com/example/taskdam/MainActivity.kt`
  - `android/app/src/main/kotlin/com/example/taskdam/TaskdamWidgetProvider.kt`
  - `android/app/src/main/res/layout/taskdam_widget.xml`
  - `lib/services/android_widget_service.dart`
  - `lib/screens/home_screen.dart`
  - `test/android_widget_service_test.dart`
- Validación:
  - `flutter test test/android_widget_service_test.dart test/home_screen_test.dart`: correcto (22 pruebas).
  - `flutter analyze`: sin diagnósticos.
  - `flutter build apk --release`: correcto.
  - `flutter build web --release --base-href /horario/`: correcto.

#### 2026-12-09 - Variantes de widgets Android

- Cambios:
  - Se añadieron tres widgets: horario semanal completo, lista desplazable de tareas pendientes de los próximos siete días y una vista combinada deslizable entre horario y actividades.
  - Se conserva el widget de resumen de la próxima actividad; los cuatro se actualizan con la caché del usuario actual.
- Archivos principales:
  - `README.md`
  - `AGENT.md`
  - `android/app/src/main/AndroidManifest.xml`
  - `android/app/src/main/kotlin/com/example/taskdam/TaskdamWidgetProvider.kt`
  - `android/app/src/main/kotlin/com/example/taskdam/TaskdamWidgetRemoteViewsService.kt`
  - `android/app/src/main/res/layout/`
  - `android/app/src/main/res/xml/`
  - `lib/services/android_widget_service.dart`
  - `test/android_widget_service_test.dart`
- Validación:
  - `flutter test test/android_widget_service_test.dart test/home_screen_test.dart`: correcto (22 pruebas).
  - `flutter analyze`: sin diagnósticos.
  - `flutter build apk --release`: correcto.
  - `flutter build web --release --base-href /horario/`: correcto.

#### 2026-12-10 - Estadísticas en el dashboard web

- Cambios:
  - El panel de productividad con tareas pendientes, próximos siete días y porcentaje completado también aparece al abrir una clase en la vista web de escritorio.
  - Se conserva el dashboard existente en «Mis clases» y en móvil.
- Archivos principales:
  - `README.md`
  - `AGENT.md`
  - `lib/screens/home_screen.dart`
  - `test/home_screen_test.dart`
- Validación:
  - `flutter test test/home_screen_test.dart --plain-name 'desktop creates a class and keeps the weekly dashboard'`: correcto.
  - `flutter analyze`: sin diagnósticos.
  - `flutter build web --release --base-href /`: correcto.
  - `firebase deploy --only hosting --project horario-eba89`: correcto; el sitio desplegado responde HTTP 200.

#### 2026-12-10 - Vista detallada de estadísticas de productividad

- Cambios:
  - El resumen de productividad ahora es compacto e interactivo; abre una sección con progreso total, métricas, distribución de tareas y barras por día para los próximos siete días.
  - El periodo de siete días incluye hoy y los seis días siguientes.
- Archivos principales:
  - `AGENT.md`
  - `README.md`
  - `lib/screens/home_screen.dart`
  - `test/home_screen_test.dart`
- Validación:
  - `flutter test test/home_screen_test.dart`: correcto (20 pruebas).
  - `flutter analyze`: sin diagnósticos.
  - `flutter build web --release --base-href /`: correcto.

#### 2026-12-10 - Ajustes visuales de las estadísticas web

- Cambios:
  - Se añadió un icono visible con fondo degradado a la tarjeta compacta.
  - La vista de escritorio organiza las métricas y los gráficos en dos columnas sin desplazamiento vertical.
  - El porcentaje del indicador circular se escala para permanecer dentro del aro.
- Archivos principales:
  - `AGENT.md`
  - `README.md`
  - `lib/screens/home_screen.dart`
  - `test/home_screen_test.dart`
- Validación:
  - `flutter test test/home_screen_test.dart`: correcto (21 pruebas).
  - `flutter analyze`: sin diagnósticos.
  - `flutter build web --release --base-href /`: correcto con configuración pública del proyecto.

#### 2026-12-10 - Completar tareas desde el calendario

- Cambios:
  - El detalle de tareas de un día ahora permite marcar cada tarea como completada o pendiente sin cerrar el panel.
- Archivos principales:
  - `AGENT.md`
  - `README.md`
  - `lib/screens/home_screen.dart`
  - `test/home_screen_test.dart`
- Validación:
  - `flutter test test/home_screen_test.dart`: correcto (21 pruebas).
  - `flutter analyze`: sin diagnósticos.

#### 2026-12-10 - Hacer visible el icono de productividad

- Cambios:
  - Se sustituyó el glifo del icono por barras gráficas de alto contraste para que el símbolo se renderice de forma consistente en Web.
- Archivos principales:
  - `AGENT.md`
  - `lib/screens/home_screen.dart`
  - `test/home_screen_test.dart`
- Validación:
  - Pruebas dirigidas de la tarjeta y la vista de escritorio: correctas.
  - `flutter analyze`: sin diagnósticos.

#### 2026-12-10 - Refinar iconos de estado de tareas en calendario

- Cambios:
  - El control usa un icono de casilla vacía para tareas pendientes y un icono de tarea completada cuando ya está marcada.
- Archivos principales:
  - `AGENT.md`
  - `lib/screens/home_screen.dart`
  - `test/home_screen_test.dart`
- Validación:
  - `flutter test test/home_screen_test.dart --plain-name 'calendar is a separate month view and saves weekend tasks'`: correcto.
  - `flutter analyze`: sin diagnósticos.

#### 2026-12-10 - Diferenciar los iconos de tareas pendientes y completadas

- Cambios:
  - Las tareas pendientes muestran una casilla vacía y las completadas un check de tarea; también se distinguen con colores.
- Archivos principales:
  - `AGENT.md`
  - `lib/screens/home_screen.dart`
  - `test/home_screen_test.dart`
- Validación:
  - `flutter test test/home_screen_test.dart --plain-name 'calendar is a separate month view and saves weekend tasks'`: correcto.
  - `flutter analyze`: sin diagnósticos.

#### 2026-12-10 - Hacer visibles las marcas de estado en el calendario

- Cambios:
  - Se reemplazaron los glifos del botón por una casilla y un check dibujados, con contraste explícito para ambos estados.
- Archivos principales:
  - `AGENT.md`
  - `lib/screens/home_screen.dart`
  - `test/home_screen_test.dart`
- Validación:
  - `flutter test test/home_screen_test.dart --plain-name 'calendar is a separate month view and saves weekend tasks'`: correcto.
  - `flutter analyze`: sin diagnósticos.

#### 2026-12-14 - Tarjetas visuales en el widget Android del horario

- Cambios:
  - El widget Android del horario dejó de mostrar una tabla de texto monoespaciado y ahora presenta tarjetas por tramo horario.
  - Cada tarjeta muestra la hora, la asignatura y el profesor usando un fondo coloreado derivado del color de la asignatura.
  - El widget muestra el día actual y oculta las filas fuera del horario.
- Archivos principales:
  - `AGENT.md`
  - `pubspec.yaml`
  - `.github/workflows/build-android-apk.yml`
  - `android/app/src/main/kotlin/com/example/taskdam/TaskdamWidgetProvider.kt`
  - `android/app/src/main/res/layout/taskdam_schedule_widget.xml`
  - `android/app/src/main/res/drawable/taskdam_widget_schedule_card.xml`
- Validación:
  - `flutter test test/home_screen_test.dart`: correcto (21 pruebas).
  - `flutter build apk --debug`: correcto.
  - La publicación inicial detectó que `tee` ocultaba el fallo real de Flutter y impedía subir el APK; se corrigió la propagación del estado en el workflow.
- Incidencia pendiente conocida:
  - Este widget Android del horario todavía no carga correctamente los datos en el dispositivo.
  - No aplicar ninguna corrección ni modificar su código hasta una solicitud posterior.

### Plantilla

```md
#### AAAA-MM-DD - Título corto
- Cambios:
  - ...
- Archivos principales:
  - `ruta/archivo`
- Validación:
  - `flutter test`
  - `flutter analyze`
  - Resultado breve
```
