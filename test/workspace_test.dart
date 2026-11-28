import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_app_biodemeter/core/constants/api_constants.dart';
import 'package:flutter_app_biodemeter/core/network/dio_interceptor.dart';
import 'package:flutter_app_biodemeter/core/services/service_locator.dart';
import 'package:flutter_app_biodemeter/core/services/session_manager.dart';
import 'package:flutter_app_biodemeter/core/services/workspace_api.dart';
import 'package:flutter_app_biodemeter/core/ui/theme.dart';
import 'package:flutter_app_biodemeter/features/chatbot/presentation/pages/chatbot_page.dart';
import 'package:flutter_app_biodemeter/features/workspace/presentation/plant_health_page.dart';
import 'package:flutter_app_biodemeter/features/workspace/presentation/green_rewards_page.dart';
import 'package:flutter_app_biodemeter/features/auth/data/repositories/auth_repository_impl.dart';
import 'package:flutter_app_biodemeter/features/workspace/presentation/devices_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    if (const bool.fromEnvironment('CAPTURE_LAYOUT')) {
      final configFile = File('.dart_tool/package_config.json').absolute;
      final config = jsonDecode(await configFile.readAsString()) as Map;
      final flutter = (config['packages'] as List).firstWhere((p) => p['name'] == 'flutter') as Map;
      final sdk = Directory.fromUri(configFile.uri.resolve(flutter['rootUri'] as String)).parent.parent.path;
      for (final entry in {
        'Roboto': 'roboto-regular.ttf',
        'Ahem': 'roboto-regular.ttf',
        'MaterialIcons': 'materialicons-regular.otf',
      }.entries) {
        final bytes = await File(
          '$sdk/bin/cache/artifacts/material_fonts/${entry.value}',
        ).readAsBytes();
        await (FontLoader(
          entry.key,
        )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
      }
    }
  });
  late Dio dio;
  late WorkspaceApi api;
  late List<RequestOptions> calls;
  bool assistantEnabled = true;
  Json proposal = {};

  setUp(() async {
    await sl.reset();
    FlutterSecureStorage.setMockInitialValues({
      'token': 'session-token',
      'userId': '7',
      'email': 'test@example.com',
    });
    setupLocator();
    await sl.unregister<Dio>();
    dio = Dio();
    calls = [];
    assistantEnabled = true;
    proposal = {
      'id': 'proposal-123',
      'plantId': 42,
      'actuator': 'WATER_PUMP',
      'durationSeconds': 5,
      'status': 'AWAITING_CONFIRMATION',
      'expiresAt': DateTime.now()
          .add(const Duration(minutes: 5))
          .toIso8601String(),
    };
    dio.interceptors.add(DioInterceptor(sl<SessionManager>()));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (o, h) {
          calls.add(o);
          final path = o.uri.path;
          if (path.endsWith('/iot/nodes/by-profile/90')) {
            h.reject(
              DioException(
                requestOptions: o,
                response: Response(requestOptions: o, statusCode: 404),
              ),
            );
            return;
          }
          final dynamic body = switch (path) {
            final p when p.endsWith('/capabilities') => {
              'assistant': assistantEnabled,
              'actuatorCommands': true,
              'plantAnalysis': false,
              'rewards': false,
            },
            final p when p.endsWith('/profiles/by-user-id') => {
              'id': 90,
              'userId': 7,
              'personName': 'Test',
              'subscriptionPlan': 'BASIC',
            },
            final p when p.endsWith('/plants/by-profile/90') => [
              {
                'id': 42,
                'profileId': 90,
                'name': 'Monstera',
                'species': 'Monstera deliciosa',
              },
            ],
            final p when p.endsWith('/plant-analyses') && o.method == 'GET' => {
              'items': [],
              'nextCursor': null,
            },
            final p when p.endsWith('/plant-analyses') => {
              'id': 'analysis-123',
              'status': 'QUEUED',
            },
            final p when p.endsWith('/agent/conversations') => {
              'id': 'conversation-123',
            },
            final p when p.endsWith('/messages') => {
              'reply': 'Puedes revisar esta propuesta de riego.',
              'proposal': proposal,
            },
            final p when p.endsWith('/confirm') => {
              'commandId': 'proposal-123',
              'status': 'EXECUTED',
            },
            final p when p.endsWith('/cancel') => {
              ...proposal,
              'status': 'CANCELLED',
            },
            final p when p.endsWith('/rewards') => {
              'items': [],
              'nextCursor': null,
            },
            final p when p.endsWith('/wallet') => null,
            final p when p.endsWith('/authentication/sign-in') => {
              'id': 7,
              'email': 'test@example.com',
              'token': 'new-token',
            },
            final p when p.endsWith('/me') => {
              'id': 7,
              'roles': ['ROLE_USER'],
            },
            final p when p.contains('/actuator-command-proposals/') => proposal,
            final p when p.endsWith('/agent/conversations/conversation-123') =>
              {'id': 'conversation-123', 'messages': []},
            _ => <String, dynamic>{},
          };
          h.resolve(Response(requestOptions: o, data: body, statusCode: 200));
        },
      ),
    );
    sl.registerLazySingleton<Dio>(() => dio);
    api = sl<WorkspaceApi>();
  });
  tearDown(() async {
    await sl.reset();
    dio.close();
  });

  test(
    'personal API carries JWT; explicit /me token survives session interceptor',
    () async {
      await api.capabilities();
      expect(calls.single.headers['Authorization'], 'Bearer session-token');
      calls.clear();
      final user = await AuthRepositoryImpl(
        dio,
      ).signIn('test@example.com', 'password');
      expect(user.id, 7);
      expect(calls.last.uri.path, '/api/v1/me');
      expect(calls.last.headers['Authorization'], 'Bearer new-token');
      expect(calls.first.headers.containsKey('Authorization'), false);
      expect(
        ApiConstants.baseUrl,
        'https://plantsync-backend.onrender.com/api/v1',
      );
    },
  );

  test('multipart photo includes plant and stable idempotency key', () async {
    await api.submitImage(
      Uint8List.fromList([137, 80, 78, 71]),
      'leaf.PNG',
      42,
      'retry-key-123',
    );
    final request = calls.single;
    expect(request.headers['Idempotency-Key'], 'retry-key-123');
    final form = request.data as FormData;
    expect(form.fields.single.key, 'plantId');
    expect(form.fields.single.value, '42');
    expect(form.files.single.key, 'image');
    expect(form.files.single.value.contentType.toString(), 'image/png');
    calls.clear();
    await expectLater(
      api.submitImage(Uint8List(0), 'empty.png', null, 'key'),
      throwsArgumentError,
    );
    await expectLater(
      api.submitImage(Uint8List(4), 'leaf.gif', null, 'key'),
      throwsArgumentError,
    );
    await expectLater(
      api.submitImage(Uint8List(10 * 1024 * 1024 + 1), 'huge.jpg', null, 'key'),
      throwsArgumentError,
    );
    expect(calls, isEmpty);
  });

  testWidgets(
    'assistant sends context, then requires explicit review and confirmation',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(theme: AppTheme.lightTheme, home: const ChatbotPage()),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<int>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Monstera').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '¿Necesita agua?');
      await tester.tap(find.byTooltip('Enviar consulta'));
      await tester.pumpAndSettle();
      final sent = calls.firstWhere((o) => o.uri.path.endsWith('/messages'));
      expect(sent.data, {'content': '¿Necesita agua?', 'plantId': 42});
      expect(calls.where((o) => o.uri.path.endsWith('/confirm')), isEmpty);
      await tester.tap(find.text('Revisar acción'));
      await tester.pumpAndSettle();
      expect(find.text('Confirmar acción'), findsOneWidget);
      expect(calls.where((o) => o.uri.path.endsWith('/confirm')), isEmpty);
      await tester.tap(find.text('Confirmar'));
      await tester.pumpAndSettle();
      expect(
        calls
            .where((o) => o.uri.path.endsWith('/confirm'))
            .single
            .headers['Idempotency-Key'],
        'proposal-123',
      );
      expect(find.text('Ejecutado'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('disabled assistant and analysis never send mutations', (
    tester,
  ) async {
    assistantEnabled = false;
    await tester.pumpWidget(MaterialApp(home: const ChatbotPage()));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<IconButton>(
            find.byWidgetPredicate(
              (w) => w is IconButton && w.tooltip == 'Enviar consulta',
            ),
          )
          .onPressed,
      isNull,
    );
    await tester.pumpWidget(const MaterialApp(home: PlantHealthPage()));
    await tester.pumpAndSettle();
    expect(
      find.text('El análisis de fotos aún no está habilitado en el servidor.'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, 'Galería'),
          )
          .onPressed,
      isNull,
    );
    expect(calls.where((o) => o.method == 'POST'), isEmpty);
  });

  testWidgets('rewards empty state makes web wallet handoff clear', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.lightTheme, home: const GreenRewardsPage()),
    );
    await tester.pumpAndSettle();
    expect(find.text('Conecta tu billetera'), findsOneWidget);
    expect(find.text('Abrir billetera en la web'), findsOneWidget);
    expect(calls.where((o) => o.method == 'POST'), isEmpty);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('first device can be linked when node list returns 404', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: DevicesPage()));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FloatingActionButton>(find.byType(FloatingActionButton))
          .onPressed,
      isNotNull,
    );
    expect(
      find.text(
        'Aún no tienes dispositivos. Vincula uno con su código para comenzar.',
      ),
      findsOneWidget,
    );
    expect(calls.where((o) => o.method == 'POST'), isEmpty);
  });

  testWidgets('expired proposals cannot be confirmed', (tester) async {
    proposal['expiresAt'] = DateTime.now()
        .subtract(const Duration(minutes: 1))
        .toIso8601String();
    await tester.pumpWidget(const MaterialApp(home: ChatbotPage()));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Revisa mi planta');
    await tester.tap(find.byTooltip('Enviar consulta'));
    await tester.pumpAndSettle();
    expect(find.text('Revisar acción'), findsNothing);
    expect(calls.where((o) => o.uri.path.endsWith('/confirm')), isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('mobile layouts fit 390px and accessible text', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final pages = <String, Widget>{
      'health': const PlantHealthPage(),
      'assistant': const ChatbotPage(),
      'rewards': const GreenRewardsPage(),
    };
    for (final entry in pages.entries) {
      final boundaryKey = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.2)),
            child: child!,
          ),
          home: RepaintBoundary(key: boundaryKey, child: entry.value),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: entry.key);
      if (const bool.fromEnvironment('CAPTURE_LAYOUT')) {
        final boundary =
            boundaryKey.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 2);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          final directory = Directory('build/review');
          await directory.create(recursive: true);
          await File(
            '${directory.path}/${entry.key}.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }
      await tester.pumpWidget(const SizedBox());
    }
  });

  test(
    'known server limits are translated without exposing provider bodies',
    () {
      final error = DioException(
        requestOptions: RequestOptions(),
        response: Response(
          requestOptions: RequestOptions(),
          statusCode: 409,
          data: {'code': 'SENSOR_DATA_STALE'},
        ),
      );
      expect(
        workspaceError(error),
        'El dispositivo necesita lecturas recientes.',
      );
    },
  );
}
