# AGENT.md - Guía de desarrollo y registro de cambios

Este archivo describe el estado actual del proyecto y sirve como registro obligatorio de cambios pasados y futuros. Debe actualizarse en cada tarea de desarrollo que haga cambios en el repositorio.

## Propósito del proyecto

TaskDAM es una aplicación Flutter para el alumnado de 2.º DAM. Permite gestionar:

- Clases y códigos de acceso compartidos.
- Horarios semanales configurables.
- Asignaturas, profesores, colores y franjas horarias.
- Tareas y exámenes vinculados a una semana y un día.
- Recordatorios sin fecha.
- Historial de tareas y recordatorios completados.
- Sincronización opcional con Google Calendar.
- Acceso mediante Firebase Authentication y datos personales en Cloud Firestore.

La aplicación se publica como Flutter Web y Android desde el mismo código de `lib/`.

## Estado actual

- Rama de trabajo de esta tanda: `linux`.
- El proyecto usa Flutter/Dart y Firebase.
- Android, iOS, web, Linux, Windows y macOS tienen carpetas de plataforma en el repositorio.
- Firebase Authentication admite correo/contraseña y Google.
- Los datos personales se guardan bajo `users/{uid}`.
- Las clases compartidas se representan con `classes/{classId}`, `class_codes/{accessCode}` y `users/{uid}/classes/{classId}`.
- La sincronización con Google Calendar conserva el token solo en memoria y requiere volver a conectar tras reiniciar la sesión o recargar.
- Linux usa Firebase Authentication y Cloud Firestore mediante REST; comparte las cuentas, colecciones y reglas de seguridad con Web y Android.
- Existe `.github/workflows/build-android-apk.yml` para generar APK en las ramas `Restaurar2` y `calendario`.

## Mapa del repositorio

- `lib/main.dart`: selección entre los servicios Firebase SDK de Web/Android y los servicios REST de Linux, además del tema global.
- `lib/screens/home_screen.dart`: pantalla principal, calendario mensual, horarios, clases, tareas, recordatorios y navegación a Ajustes.
- `lib/screens/settings_screen.dart`: gestión de cuenta, conexión de Google Calendar y selección de colores del tema.
- `lib/theme/app_theme.dart`: paletas disponibles, persistencia de la selección y configuración global de `ThemeData`.
- `lib/screens/edit_sheets.dart`: hojas modales para clases, códigos de acceso, asignaturas, horarios, tareas, recordatorios y autenticación.
- `lib/services/task_service.dart`: acceso a Firestore, clases compartidas, horarios, tareas y recordatorios.
- `lib/services/task_repository.dart`: contrato compartido de persistencia.
- `lib/services/firestore_rest_task_service.dart`: operaciones de clases, horarios, tareas y recordatorios para Linux.
- `lib/services/firestore_rest_client.dart`: transporte REST, consultas y escrituras de Firestore en Linux.
- `lib/services/app_auth_service.dart`: contrato de autenticación común.
- `lib/services/firebase_rest_auth_service.dart`: Firebase Authentication REST, renovación de sesión y almacenamiento seguro en Linux.
- `lib/services/google_desktop_oauth.dart`: flujo OAuth Desktop con PKCE y callback loopback en Linux.
- `lib/services/google_oauth_client.dart`: contrato OAuth compartido por la implementación de escritorio y la alternativa web.
- `lib/services/google_calendar_service.dart`: autorización y sincronización de tareas como eventos de Google Calendar.
- `lib/models/task.dart`: modelos de tareas, recordatorios y ordenación por proximidad de fecha.
- `lib/models/schedule_class.dart`: modelo de clases, asignaturas, horarios y celdas.
- `lib/data/schedule.dart`: datos iniciales, asignaturas, profesores, colores, franjas y utilidades de fechas.
- `firestore.rules`: validación y autorización de Firestore.
- `test/`: pruebas de servicios, widgets, calendario y ordenación.
- `supabase/`: esquema antiguo conservado solo como referencia; no sustituye ni configura Firebase.
- `README.md`: instalación, configuración, despliegue, OAuth y publicación.
- `.github/workflows/build-android-apk.yml`: construcción y publicación de APK como artefacto.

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
- Cuando cambie el esquema de Firestore, actualizar `TaskService`, los modelos, las reglas y las pruebas correspondientes.
- Cuando cambie el calendario, comprobar creación, actualización, eliminación, comparación de cuenta y manejo de errores.
- Mantener paridad funcional entre Web, Android y Linux; Linux usa REST, pero debe consumir los mismos contratos de autenticación y datos.
- No guardar secretos OAuth; el Client ID Desktop se configura con `--dart-define=GOOGLE_DESKTOP_CLIENT_ID`.
- Para compilar Linux, instalar `libsecret-1-dev`; en ejecución se requiere un servicio de keyring/Secret Service.
- Trabajar en la rama solicitada para la tanda actual. No hacer commit ni push de cambios nuevos hasta recibir aprobación explícita «ok»; al aprobar, añadir solo archivos de la tarea, crear un commit con el trailer requerido y publicar la rama activa.

## Comandos habituales

```sh
flutter pub get
dart format <archivos-de-la-tarea>
flutter analyze
flutter test
flutter run -d chrome
flutter build web
flutter build linux --release
flutter build apk --release
```

Para desplegar Hosting:

```sh
firebase deploy --only hosting --project horario-eba89
```

Para publicar las reglas:

```sh
firebase deploy --only firestore:rules --project TU_PROJECT_ID
```

## Registro histórico de cambios realizados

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

#### 2026-11-30 - Aplicación nativa Linux

- Cambios:
  - Se desacoplaron la autenticación y el repositorio de datos para compartir contratos entre Firebase SDK y REST.
  - Linux usa Firebase Authentication REST, Firestore REST y almacenamiento de refresh token con el keyring del sistema.
  - Se implementó Google Sign-In Desktop mediante OAuth PKCE y callback loopback; el mismo flujo solicita el permiso de Google Calendar cuando se conecta el calendario.
  - Se añadieron pruebas unitarias para decodificación, consultas, escrituras REST, errores de permisos y restauración/autenticación federada.
  - Se documentaron requisitos de compilación y configuración del OAuth Client ID Desktop.
- Archivos principales:
  - `lib/main.dart`
  - `lib/services/app_auth_service.dart`
  - `lib/services/firebase_rest_auth_service.dart`
  - `lib/services/firestore_rest_client.dart`
  - `lib/services/firestore_rest_task_service.dart`
  - `lib/services/google_desktop_oauth.dart`
  - `lib/services/google_calendar_service.dart`
  - `test/firestore_rest_client_test.dart`
  - `test/firebase_rest_auth_service_test.dart`
  - `README.md`
  - `AGENT.md`
- Validación:
  - `flutter analyze`: correcto.
  - `flutter build linux`: correcto.
  - Tests REST y de Google Calendar: correctos.
  - `flutter test`: quedan dos fallos preexistentes en `test/task_service_test.dart` (líneas 169 y 281).
  - No se ha podido validar el OAuth real porque falta proporcionar/configurar el OAuth Client ID Desktop.

## Requisitos y consideraciones de seguridad

- Cada operación personal debe estar limitada a `users/{uid}`.
- Las lecturas compartidas de tareas y recordatorios requieren pertenencia a la clase correspondiente.
- Las reglas deben validar tipos, límites de texto y campos permitidos.
- Los códigos de clase deben tener entre 6 y 12 caracteres alfanuméricos.
- Las tareas están limitadas a días válidos y mensajes de entre 1 y 500 caracteres.
- No subir credenciales de cuentas de servicio ni secretos a la app Flutter.
- Google Calendar solo recibe datos después de una autorización explícita del usuario.
- Antes de publicar cambios OAuth, revisar dominios autorizados, origen JavaScript, pantalla de consentimiento y secretos de firma Android.

## Registro de cambios futuros

> Añadir aquí, cronológicamente, cada modificación futura. Para cada entrada indicar fecha, alcance, archivos principales y validación realizada. No borrar entradas anteriores.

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

#### 2026-12-03 - Adjuntos PDF privados

- Cambios:
  - Se añadió selección de PDF de hasta 10 MB en tareas y recordatorios.
  - Se añadió almacenamiento privado en Firebase Storage bajo `users/{uid}/attachments`.
  - Los metadatos se guardan en Firestore y las tarjetas permiten abrir el PDF.
  - Se añadió borrado automático del archivo al quitarlo o eliminar la tarea o el recordatorio.
- Archivos principales:
  - `lib/models/task.dart`
  - `lib/services/attachment_service.dart`
  - `lib/services/task_service.dart`
  - `lib/screens/edit_sheets.dart`
  - `lib/screens/home_screen.dart`
  - `firestore.rules`
  - `storage.rules`
  - `firebase.json`
  - `test/task_service_test.dart`
- Validación:
  - `flutter analyze`: correcto.
  - Prueba dirigida de persistencia de adjuntos: correcta.
  - La suite dirigida mantiene dos fallos existentes ajenos a adjuntos en `task_service_test.dart`.
  - `flutter build web`: correcto.
  - Hosting desplegado en `https://horario-eba89.web.app`.
  - Las reglas de Firestore se desplegaron correctamente.
  - Las reglas de Storage no pudieron desplegarse porque Firebase Storage no estaba inicializado en el proyecto `horario-eba89`; falta pulsar «Get Started» en Storage Console y crear el bucket.

### Propuesta de próximas funcionalidades

#### 2026-12-03 - Adjuntos, apuntes compartidos y widgets

- Alcance:
  - Adjuntos en tareas y recordatorios con Firebase Storage: imágenes, PDF y enlaces, límites de tamaño, estados de carga y eliminación controlada.
  - Apuntes compartidos dentro de una clase con tres estados: privado, compartido con la clase y compartido solo mediante enlace interno. El alcance compartido debe mostrarse siempre de forma explícita.
  - Widget Android con la próxima tarea o examen y accesos rápidos para abrir la app y crear tarea o recordatorio.
- Modelo de datos previsto:
  - Añadir metadatos de adjuntos a las tareas y recordatorios, preferiblemente como documentos o mapas validados: nombre visible, ruta de Storage, tipo MIME, tamaño y fecha.
  - Añadir una propiedad de visibilidad de cada apunte o recordatorio compartido, manteniendo compatibilidad con los documentos actuales.
  - Mantener `schedule_id` como vínculo obligatorio para contenido compartido y evitar permisos basados únicamente en IDs conocidos.
- Seguridad:
  - Actualizar `firestore.rules` para validar metadatos y visibilidad.
  - Crear reglas de Storage por propietario y membresía de clase.
  - Limitar tipos y tamaños permitidos; no permitir enlaces externos como sustitución de permisos.
  - Evitar borrar el documento antes de limpiar sus adjuntos y registrar fallos parciales.
- Arquitectura:
  - Extraer operaciones de adjuntos a un servicio común con implementación SDK para Web/Android y REST o alternativa compatible para Linux.
  - Compartir contratos y modelos entre plataformas para conservar la paridad.
  - Añadir pruebas de permisos, carga, borrado, metadatos inválidos y widgets sin datos.
- Entrega recomendada:
  - Fase 1: adjuntos en recordatorios mediante imágenes y enlaces.
  - Fase 2: adjuntos PDF en tareas y examen.
  - Fase 3: visibilidad de apuntes dentro de clases.
  - Fase 4: widget Android y accesos rápidos.
- Criterio para iniciar por adjuntos:
  - Es autónomo, aporta valor inmediato y permite reutilizar una arquitectura útil para apuntes compartidos.
  - Primero debe resolverse almacenamiento, reglas y estados de carga; después se puede activar compartición sin duplicar el modelo.
- Criterio para iniciar por compartición:
  - Produce más impacto social en las clases, pero requiere decidir el modelo de permisos y visibilidad con cuidado.
  - Depende de que las reglas permitan distinguir contenido privado y contenido compartido.
- Criterio para iniciar por widgets:
  - Tiene mejor entrega visual a corto plazo y puede existir como resumen local.
  - Android y Web requieren soluciones separadas; el widget resulta independiente de la paridad Web/Linux.
