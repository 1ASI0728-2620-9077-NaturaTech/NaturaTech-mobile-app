import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../../../../core/services/service_locator.dart';
import '../../../../core/services/session_manager.dart';
import '../../../../core/services/workspace_api.dart';
import '../../../plants/domain/models/plant.dart';
import '../../../workspace/presentation/workspace_widgets.dart';

class ChatbotPage extends StatefulWidget {
  final List<Plant> plants;
  const ChatbotPage({super.key, this.plants = const []});
  @override
  State<ChatbotPage> createState() => _ChatbotPageState();
}

class _ChatbotPageState extends State<ChatbotPage> {
  final _api = sl<WorkspaceApi>();
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _storage = const FlutterSecureStorage();
  List<Plant> _plants = [];
  final List<Json> _messages = [];
  final Map<String, Json> _proposals = {}, _commands = {};
  String? _conversationId, _storageKey, _error;
  int? _plantId;
  bool _loading = true, _sending = false, _enabled = false, _actionBusy = false;
  bool _actionsEnabled = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final capabilities = await _api.capabilities();
      final plants = await loadWorkspacePlants();
      final userId = await sl<SessionManager>().getUserId();
      _storageKey = 'plantsync_conversation_$userId';
      _conversationId = await _storage.read(key: _storageKey!);
      if (_conversationId != null) {
        Json? history;
        try {
          history = await _api.conversation(_conversationId!);
        } on DioException catch (e) {
          if (e.response?.statusCode != 404) rethrow;
          await _storage.delete(key: _storageKey!);
          _conversationId = null;
          _messages.clear();
        }
        if (history != null) {
          _messages.clear();
          _messages.addAll(
            (history['messages'] as List).map((m) => Json.from(m as Map)),
          );
          for (final m in _messages) {
            final id = m['proposalId']?.toString();
            if (id != null) {
              _proposals[id] = await _api.proposal(id);
              if (_proposals[id]!['status'] == 'CONFIRMED') {
                _commands[id] = await _api.command(id);
              }
            }
          }
        }
      }
      if (!mounted) return;
      setState(() {
        _plants = plants;
        _enabled = capabilities['assistant'] == true;
        _actionsEnabled = capabilities['actuatorCommands'] == true;
      });
      _schedulePoll();
    } catch (e) {
      if (mounted) setState(() => _error = workspaceError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _schedulePoll() {
    _timer?.cancel();
    if (_commands.values.any(
      (c) => ['QUEUED', 'SENT', 'ACKNOWLEDGED'].contains(c['status']),
    )) {
      _timer = Timer(const Duration(seconds: 5), _poll);
    }
  }

  Future<void> _poll() async {
    try {
      for (final id in _commands.keys.toList()) {
        if ([
          'QUEUED',
          'SENT',
          'ACKNOWLEDGED',
        ].contains(_commands[id]!['status'])) {
          final command = await _api.command(id);
          if (!mounted) return;
          setState(() => _commands[id] = command);
        }
      }
    } catch (e) {
      if (mounted) setState(() => _error = workspaceError(e));
    }
    if (mounted) _schedulePoll();
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending || !_enabled) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      if (_conversationId == null) {
        final conversation = await _api.createConversation();
        _conversationId = conversation['id'].toString();
        await _storage.write(key: _storageKey!, value: _conversationId);
      }
      final result = await _api.message(_conversationId!, text, _plantId);
      if (!mounted) return;
      _input.clear();
      final proposal = result['proposal'];
      setState(() {
        _messages.add({'role': 'user', 'content': text});
        _messages.add({
          'role': 'assistant',
          'content': result['reply'],
          if (proposal is Map) 'proposalId': proposal['id'],
        });
        if (proposal is Map) {
          _proposals[proposal['id'].toString()] = Json.from(proposal);
        }
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.animateTo(
            _scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
          );
        }
      });
    } catch (e) {
      if (mounted) setState(() => _error = workspaceError(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _action(Json proposal, bool confirm) async {
    if (_actionBusy) return;
    if (confirm) {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Confirmar acción'),
          content: Text(
            '${proposal['actuator'] == 'WATER_PUMP' ? 'Activar riego' : 'Encender luz'} durante ${proposal['durationSeconds']} segundos. El servidor comprobará las lecturas y los límites del dispositivo.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Volver'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Confirmar'),
            ),
          ],
        ),
      );
      if (accepted != true || !mounted) return;
    }
    setState(() {
      _actionBusy = true;
      _error = null;
    });
    final id = proposal['id'].toString();
    try {
      if (confirm) {
        final command = await _api.confirm(id);
        if (!mounted) return;
        setState(() {
          _commands[id] = command;
          _proposals[id] = {...proposal, 'status': 'CONFIRMED'};
        });
        _schedulePoll();
      } else {
        final cancelled = await _api.cancel(id);
        if (mounted) setState(() => _proposals[id] = cancelled);
      }
    } catch (e) {
      if (mounted) setState(() => _error = workspaceError(e));
    } finally {
      if (mounted) setState(() => _actionBusy = false);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Asistente'),
      actions: [
        IconButton(
          tooltip: 'Nueva conversación',
          icon: const Icon(Icons.add_comment_outlined),
          onPressed: _sending || _loading
              ? null
              : () async {
                  if (_storageKey != null) {
                    await _storage.delete(key: _storageKey!);
                  }
                  if (!mounted) return;
                  _timer?.cancel();
                  setState(() {
                    _conversationId = null;
                    _messages.clear();
                    _proposals.clear();
                    _commands.clear();
                  });
                },
        ),
      ],
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: PlantSelector(
                  plants: _plants,
                  value: _plantId,
                  onChanged: _sending
                      ? null
                      : (v) => setState(() => _plantId = v),
                ),
              ),
              if (_error != null) WorkspaceNotice(_error!, onRetry: _init),
              if (!_enabled && _error == null)
                const WorkspaceNotice(
                  'El asistente aún no está habilitado en el servidor.',
                ),
              Expanded(
                child: _messages.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(32),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.auto_awesome_outlined,
                                size: 52,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                              const SizedBox(height: 16),
                              const Text(
                                'Un poco de ayuda para tu jardín',
                                style: TextStyle(fontSize: 22),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                _plants.isEmpty
                                    ? 'Agrega tu primera planta en Mi jardín para recibir consejos personalizados.'
                                    : 'Elige una planta y pregunta por sus cuidados. Tú decides si confirmas las acciones propuestas.',
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListView.builder(
                        controller: _scroll,
                        padding: const EdgeInsets.all(16),
                        itemCount: _messages.length,
                        itemBuilder: (context, i) {
                          final m = _messages[i];
                          final user = m['role'] == 'user';
                          final p = _proposals[m['proposalId']];
                          final expiry = DateTime.tryParse(
                            p?['expiresAt']?.toString() ?? '',
                          );
                          final canAct =
                              _actionsEnabled &&
                              p?['status'] == 'AWAITING_CONFIRMATION' &&
                              expiry != null &&
                              expiry.isAfter(DateTime.now());
                          return Align(
                            alignment: user
                                ? Alignment.centerRight
                                : Alignment.centerLeft,
                            child: Card(
                              color: user
                                  ? Theme.of(
                                      context,
                                    ).colorScheme.primaryContainer
                                  : null,
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      user ? 'Tú' : 'PlantSync',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    SelectableText(
                                      m['content']?.toString() ?? '',
                                    ),
                                    if (p != null) ...[
                                      const Divider(),
                                      Text(
                                        '${p['actuator'] == 'WATER_PUMP' ? 'Riego' : 'Luz de cultivo'} · ${p['durationSeconds']} s',
                                      ),
                                      Text(
                                        statusLabel(
                                          _commands[p['id']]?['status'] ??
                                              p['status'],
                                        ),
                                      ),
                                      if (canAct)
                                        Wrap(
                                          spacing: 8,
                                          children: [
                                            FilledButton(
                                              onPressed: _actionBusy
                                                  ? null
                                                  : () => _action(p, true),
                                              child: const Text(
                                                'Revisar acción',
                                              ),
                                            ),
                                            TextButton(
                                              onPressed: _actionBusy
                                                  ? null
                                                  : () => _action(p, false),
                                              child: const Text('Cancelar'),
                                            ),
                                          ],
                                        ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
              if (_sending) const LinearProgressIndicator(),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _input,
                          enabled: _enabled && !_sending,
                          minLines: 1,
                          maxLines: 4,
                          maxLength: 4000,
                          decoration: const InputDecoration(
                            hintText: 'Pregunta sobre tus plantas…',
                            counterText: '',
                          ),
                          onSubmitted: (_) => _send(),
                        ),
                      ),
                      IconButton.filled(
                        onPressed: _enabled && !_sending ? _send : null,
                        tooltip: 'Enviar consulta',
                        icon: const Icon(Icons.arrow_upward),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
  );
}
