import 'dart:math';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:http_parser/http_parser.dart';
import '../constants/api_constants.dart';

typedef Json = Map<String, dynamic>;

/// Authenticated API shared with the web workspace. Provider secrets stay on
/// the server. Mutations are never automatically retried.
class WorkspaceApi {
  final Dio dio;
  WorkspaceApi(this.dio);

  static String newKey() => List.generate(
    16,
    (_) => Random.secure().nextInt(256),
  ).map((v) => v.toRadixString(16).padLeft(2, '0')).join();

  Future<Json> get(String path, {Json? query}) async =>
      Map<String, dynamic>.from(
        (await dio.get(
              '${ApiConstants.baseUrl}$path',
              queryParameters: query,
            )).data
            as Map,
      );

  Future<Json> post(String path, {Json? data, String? key}) async =>
      Map<String, dynamic>.from(
        (await dio.post(
              '${ApiConstants.baseUrl}$path',
              data: data,
              options: Options(headers: {'Idempotency-Key': ?key}),
            )).data
            as Map,
      );

  Future<void> delete(String path) async {
    await dio.delete('${ApiConstants.baseUrl}$path');
  }

  Future<Json> capabilities() => get('/capabilities');
  Future<Json> analyses({String cursor = '0'}) =>
      get('/plant-analyses', query: {'cursor': cursor});
  Future<Json> analysis(String id) =>
      get('/plant-analyses/${Uri.encodeComponent(id)}');
  Future<void> deleteAnalysis(String id) =>
      delete('/plant-analyses/${Uri.encodeComponent(id)}');

  Future<Json> submitImage(
    Uint8List bytes,
    String name,
    int? plantId,
    String key,
  ) async {
    final extension = name.split('.').last.toLowerCase();
    final mime = switch (extension) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'webp' => 'image/webp',
      _ => throw ArgumentError('Selecciona una imagen JPG, PNG o WebP.'),
    };
    if (bytes.isEmpty || bytes.length > 10 * 1024 * 1024) {
      throw ArgumentError('La fotografía debe pesar entre 1 byte y 10 MB.');
    }
    final response = await dio.post(
      '${ApiConstants.baseUrl}/plant-analyses',
      data: FormData.fromMap({
        'image': MultipartFile.fromBytes(
          bytes,
          filename: name,
          contentType: MediaType.parse(mime),
        ),
        'plantId': ?plantId,
      }),
      options: Options(headers: {'Idempotency-Key': key}),
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Json> createConversation() => post('/agent/conversations');
  Future<Json> conversation(String id) =>
      get('/agent/conversations/${Uri.encodeComponent(id)}');
  Future<Json> message(String id, String content, int? plantId) => post(
    '/agent/conversations/${Uri.encodeComponent(id)}/messages',
    data: {'content': content, 'plantId': plantId},
  );
  Future<Json> proposal(String id) =>
      get('/actuator-command-proposals/${Uri.encodeComponent(id)}');
  Future<Json> confirm(String id) => post(
    '/actuator-command-proposals/${Uri.encodeComponent(id)}/confirm',
    data: {},
    key: id,
  );
  Future<Json> cancel(String id) =>
      post('/actuator-command-proposals/${Uri.encodeComponent(id)}/cancel');
  Future<Json> command(String id) =>
      get('/actuator-commands/${Uri.encodeComponent(id)}');
  Future<Json?> wallet() async {
    final data = (await dio.get('${ApiConstants.baseUrl}/wallet')).data;
    return data is Map ? Map<String, dynamic>.from(data) : null;
  }

  Future<Json> rewards() => get('/rewards');
  Future<Json> enroll(int plantId) =>
      post('/rewards', data: {'plantId': plantId});
  Future<Json> restart(String id) =>
      post('/rewards/${Uri.encodeComponent(id)}/restart');
  Future<Json> claim(String id) =>
      post('/rewards/${Uri.encodeComponent(id)}/claim', data: {}, key: id);
}

String workspaceError(Object error) {
  if (error is ArgumentError) return error.message.toString();
  if (error is! DioException) {
    return 'No pudimos completar la operación. Vuelve a intentarlo.';
  }
  final body = error.response?.data;
  final code = body is Map ? body['code']?.toString() : null;
  const messages = {
    'GEMINI_NOT_CONFIGURED':
        'El servicio de IA aún no está habilitado en el servidor.',
    'GEMINI_RATE_LIMITED': 'La IA alcanzó su cuota. Inténtalo más tarde.',
    'GEMINI_UNAVAILABLE': 'La IA no respondió. Inténtalo más tarde.',
    'ANALYSIS_QUOTA': 'Alcanzaste el límite diario de fotografías.',
    'AGENT_DAILY_QUOTA': 'Alcanzaste el límite diario de consultas.',
    'PLANT_HAS_NO_DEVICE': 'Vincula un dispositivo a esta planta primero.',
    'SENSOR_DATA_STALE': 'El dispositivo necesita lecturas recientes.',
    'SENSOR_DATA_MISSING': 'Todavía no hay lecturas del dispositivo.',
    'DEVICE_CAPABILITIES_NOT_APPROVED':
        'El dispositivo aún no está habilitado para estas acciones.',
    'PROPOSAL_NOT_CONFIRMABLE':
        'La propuesta caducó o ya cambió de estado. Actualiza la conversación.',
    'WATERING_NOT_NEEDED': 'La humedad actual no requiere riego.',
    'WATERING_THRESHOLD_REQUIRED':
        'Configura el umbral de humedad de la planta.',
    'DEVICE_COMMAND_IN_PROGRESS':
        'El dispositivo ya tiene una acción pendiente.',
    'DEVICE_HOURLY_LIMIT':
        'El dispositivo alcanzó su límite de acciones por hora.',
    'REWARDS_NOT_ENABLED': 'Los retos aún no están habilitados.',
    'REWARD_RULE_NOT_APPROVED':
        'La planta aún no tiene reglas de recompensa aprobadas.',
    'REWARD_NOT_ELIGIBLE': 'Aún no se completan los días de lecturas válidas.',
    'DEVICE_LINK_CHANGED': 'El dispositivo cambió de planta. Reinicia el reto.',
    'WALLET_REQUIRED':
        'Verifica tu billetera en PlantSync web antes de reclamar.',
    'SEPOLIA_NOT_CONFIGURED': 'La emisión en Sepolia aún no está configurada.',
    'IMAGE_SIZE': 'Selecciona una fotografía de hasta 10 MB.',
    'IMAGE_FORMAT': 'Selecciona una fotografía JPG, PNG o WebP.',
    'IMAGE_INVALID': 'No pudimos leer la fotografía. Selecciona otra.',
    'IMAGE_DIMENSIONS': 'Reduce la fotografía a un máximo de 12 megapíxeles.',
  };
  if (messages.containsKey(code)) return messages[code]!;
  return switch (error.response?.statusCode) {
    401 => 'Tu sesión caducó. Vuelve a iniciar sesión.',
    403 => 'No tienes permiso para realizar esta operación.',
    409 => 'El registro cambió de estado. Actualiza antes de continuar.',
    413 => 'Selecciona una fotografía de hasta 10 MB.',
    429 => 'Espera un momento antes de volver a intentarlo.',
    null => 'No pudimos conectar. Revisa tu conexión y vuelve a intentarlo.',
    _ =>
      'No pudimos completar la operación. Actualiza el estado antes de reintentar.',
  };
}

String statusLabel(dynamic status) =>
    const {
      'QUEUED': 'En cola',
      'PROCESSING': 'Analizando',
      'SUCCEEDED': 'Completado',
      'INCONCLUSIVE': 'Resultado no concluyente',
      'FAILED': 'Falló',
      'AWAITING_CONFIRMATION': 'Pendiente de tu confirmación',
      'CANCELLED': 'Cancelado',
      'EXPIRED': 'Caducó',
      'CONFIRMED': 'Confirmado',
      'SENT': 'Enviado',
      'ACKNOWLEDGED': 'Recibido por el dispositivo',
      'EXECUTED': 'Ejecutado',
      'IN_PROGRESS': 'En progreso',
      'ELIGIBLE': 'Listo para reclamar',
      'SUBMITTED': 'Emisión enviada',
    }[status] ??
    status?.toString() ??
    'Sin información';
