# PlantSync Mobile

Aplicación Flutter de NaturaTech, actualizada para el backend de Render y la experiencia de PlantSync web.

## Funciones

- Mi jardín: búsqueda por nombre o especie, registro, edición, eliminación, umbrales y clima de Lima.
- Cuidados: programación, cumplimiento e historial de tareas de las plantas de la cuenta.
- Salud: cámara o galería, validación JPG/PNG/WebP de hasta 10 MB, envío multipart con idempotencia, seguimiento de trabajos, historial paginado y eliminación. Durante la sesión, un análisis fallido puede reenviarse con su foto y planta originales. El servidor no conserva las fotos originales.
- Asistente: conversaciones del backend con contexto de planta. Restaura la última conversación de la sesión desde almacenamiento seguro; permite empezar otra. Las propuestas se revisan y confirman explícitamente; los comandos se consultan hasta finalizar. No contiene claves de Gemini ni Groq.
- Dispositivos: listado personal, registro/vinculación, desvinculación y acceso a sensores y actuadores existentes. Vincular un nodo no inicia su simulador.
- Medallas verdes: estado de billetera, inscripción y progreso de retos, reinicio confirmado y reclamación de medallas en Sepolia cuando el servidor lo permite. El estado de emisiones pendientes se consulta cada 15 segundos sin reenviar la reclamación.
- Identidad visual botánica, navegación Material 3 y temas claro/oscuro.

## Ejecución

Requiere Flutter con Dart 3.10.1 o superior y Android SDK. Las dependencias resueltas de este cambio se verificaron con Flutter 3.44.2 / Dart 3.12.2.

```powershell
flutter pub get
flutter run
```

La API predeterminada es `https://plantsync-backend.onrender.com/api/v1`. Para otro entorno:

```powershell
flutter run --dart-define=API_BASE_URL=https://tu-servidor/api/v1
```

`API_BASE_URL` es público. Las credenciales de proveedores y dispositivos pertenecen al servidor. `android/local.properties` contiene rutas locales y Flutter lo regenera según tu instalación.

## Billetera y permisos

La extensión Rabby de la web no existe dentro de Flutter. El botón de billetera abre `https://plantsync-app.netlify.app/rewards`: inicia sesión con la misma cuenta y realiza allí la conexión y firma. La app actualiza el estado al volver. No se transfieren tokens de sesión por URL. La integración nativa de firma con una billetera móvil queda pendiente.

El alcance móvil es la cuenta personal; la administración de usuarios y analítica sigue en la web. Las capacidades `/capabilities` controlan las funciones disponibles. Tener la interfaz no habilita Gemini, acciones de dispositivos ni recompensas si el servidor no los tiene configurados.

iOS incluye descripciones de permisos de cámara/fotos e inicialización de notificaciones. Su compilación y prueba requieren macOS y un dispositivo/simulador iOS.

## Validación

```powershell
dart analyze lib test
flutter test
flutter build apk --debug
```

`dart analyze` permite analizar el proyecto incluso si `flutter analyze` falla al recorrer las pruebas internas de un SDK instalado en una ruta de Windows demasiado larga.

Las pruebas controlan JWT, verificación por `/me`, multipart e idempotencia, límites de imágenes, contexto y confirmación de propuestas, capacidades deshabilitadas, propuestas caducadas, primer dispositivo sin nodos y disposición de pantallas a 390 px con texto ampliado.

Para generar capturas con fuentes reales del SDK:

```powershell
flutter test --dart-define=CAPTURE_LAYOUT=true
```

Capturas: `build/review/`. APK de desarrollo: `build/app/outputs/flutter-apk/app-debug.apk`.

Se contrastaron 19 combinaciones de ruta y método de las nuevas integraciones con el OpenAPI de Render el 27/11/2026. Esa verificación no prueba los proveedores ni la autorización con una cuenta real. Queda pendiente probar el recorrido autenticado, cámara, dispositivos, Gemini y medallas en un teléfono. El APK de desarrollo usa la firma de depuración; no es una publicación en tiendas.
