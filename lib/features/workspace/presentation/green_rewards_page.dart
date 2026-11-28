import 'dart:async';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/services/service_locator.dart';
import '../../../core/services/workspace_api.dart';
import '../../plants/domain/models/plant.dart';
import 'workspace_widgets.dart';

class GreenRewardsPage extends StatefulWidget {
  const GreenRewardsPage({super.key});
  @override
  State<GreenRewardsPage> createState() => _GreenRewardsPageState();
}

class _GreenRewardsPageState extends State<GreenRewardsPage>
    with WidgetsBindingObserver {
  final _api = sl<WorkspaceApi>();
  List<Plant> _plants = [];
  List<Json> _rewards = [];
  Json? _wallet;
  String? _error;
  int? _plantId;
  bool _loading = true, _busy = false, _enabled = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_loading && !_busy) _load();
  }

  Future<void> _load({bool silent = false}) async {
    _timer?.cancel();
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final capabilities = await _api.capabilities();
      final plants = await loadWorkspacePlants();
      final wallet = await _api.wallet();
      final page = await _api.rewards();
      final items = (page['items'] as List)
          .map((v) => Json.from(v as Map))
          .toList();
      // GET /rewards/{id} refreshes transaction status without requesting a mint.
      for (var i = 0; i < items.length; i++) {
        if ([
          'SUBMITTED',
          'IN_PROGRESS',
          'ELIGIBLE',
        ].contains(items[i]['status'])) {
          items[i] = await _api.get(
            '/rewards/${Uri.encodeComponent(items[i]['id'].toString())}',
          );
        }
      }
      if (!mounted) return;
      setState(() {
        _plants = plants;
        _wallet = wallet;
        _rewards = items;
        _enabled = capabilities['rewards'] == true;
      });
    } catch (e) {
      if (mounted) setState(() => _error = workspaceError(e));
    } finally {
      if (mounted) {
        setState(() => _loading = false);
        if (_rewards.any((r) => r['status'] == 'SUBMITTED')) {
          _timer = Timer(
            const Duration(seconds: 15),
            () => _load(silent: true),
          );
        }
      }
    }
  }

  Future<void> _mutate(Future<Json> Function() operation) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await operation();
      if (mounted) await _load(silent: true);
    } catch (e) {
      if (mounted) setState(() => _error = workspaceError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openWeb() async {
    try {
      if (!await launchUrl(
        Uri.parse('https://plantsync-app.netlify.app/rewards'),
        mode: LaunchMode.externalApplication,
      )) {
        throw StateError('Browser unavailable');
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Abre plantsync-app.netlify.app/rewards en tu navegador e inicia sesión con esta misma cuenta.',
        );
      }
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Medallas verdes'),
      actions: [
        IconButton(
          tooltip: 'Actualizar retos',
          onPressed: _busy ? null : _load,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Icon(Icons.workspace_premium_outlined, size: 72),
                const SizedBox(height: 16),
                const Text(
                  'Cada día de cuidado cuenta',
                  style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Participa en retos de 30 días con lecturas válidas de tu dispositivo. Las medallas usan la red de prueba Sepolia.',
                ),
                if (_error != null) WorkspaceNotice(_error!, onRetry: _load),
                if (!_enabled)
                  const WorkspaceNotice(
                    'Los retos aún no están habilitados en el servidor. Puedes consultar tu historial.',
                  ),
                const SizedBox(height: 16),
                Card(
                  elevation: 0,
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _wallet == null
                              ? 'Conecta tu billetera'
                              : 'Billetera verificada',
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 10),
                        if (_wallet != null)
                          SelectableText(_wallet!['address']?.toString() ?? ''),
                        const Text(
                          'Conecta y firma con Rabby desde PlantSync web usando la misma cuenta. Al volver, actualizaremos tu estado.',
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: _openWeb,
                          icon: const Icon(Icons.open_in_new),
                          label: const Text('Abrir billetera en la web'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                PlantSelector(
                  plants: _plants,
                  value: _plantId,
                  onChanged: _busy ? null : (v) => setState(() => _plantId = v),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _enabled && !_busy && _plantId != null
                      ? () => _mutate(() => _api.enroll(_plantId!))
                      : null,
                  icon: const Icon(Icons.add),
                  label: const Text('Comenzar reto'),
                ),
                const WorkspaceNotice(
                  'La planta necesita un dispositivo vinculado y reglas de cuidado aprobadas para participar.',
                ),
                const SizedBox(height: 20),
                const Text(
                  'Tus retos',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                ),
                if (_rewards.isEmpty)
                  const WorkspaceNotice(
                    'Todavía no tienes retos. Elige una planta con dispositivo para empezar.',
                  ),
                ..._rewards.map((r) {
                  final days = (r['eligibleDays'] as num? ?? 0).toInt();
                  final required = (r['requiredDays'] as num? ?? 30).toInt();
                  final matches = _plants.where((p) => p.id == r['plantId']);
                  return Card(
                    elevation: 0,
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            matches.isEmpty
                                ? 'Reto de cuidado'
                                : matches.first.name,
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(statusLabel(r['status'])),
                          const SizedBox(height: 12),
                          LinearProgressIndicator(
                            value: required > 0
                                ? (days / required).clamp(0.0, 1.0)
                                : 0,
                          ),
                          const SizedBox(height: 8),
                          Text('$days de $required días válidos'),
                          if (r['transactionHash'] != null)
                            SelectableText(
                              'Transacción: ${r['transactionHash']}',
                            ),
                          if (r['errorCode'] != null)
                            Text('Estado del reto: ${r['errorCode']}'),
                          if (_enabled && r['status'] == 'ELIGIBLE')
                            FilledButton(
                              onPressed: !_busy && _wallet != null
                                  ? () => _mutate(
                                      () => _api.claim(r['id'].toString()),
                                    )
                                  : null,
                              child: const Text('Reclamar medalla de prueba'),
                            ),
                          if (_enabled && r['status'] == 'IN_PROGRESS')
                            TextButton(
                              onPressed: _busy
                                  ? null
                                  : () async {
                                      final accepted = await showDialog<bool>(
                                        context: context,
                                        builder: (context) => AlertDialog(
                                          title: const Text(
                                            '¿Reiniciar el reto?',
                                          ),
                                          content: const Text(
                                            'Comenzará un nuevo período de cuidado.',
                                          ),
                                          actions: [
                                            TextButton(
                                              onPressed: () =>
                                                  Navigator.pop(context, false),
                                              child: const Text('Volver'),
                                            ),
                                            FilledButton(
                                              onPressed: () =>
                                                  Navigator.pop(context, true),
                                              child: const Text('Reiniciar'),
                                            ),
                                          ],
                                        ),
                                      );
                                      if (accepted == true && mounted) {
                                        await _mutate(
                                          () =>
                                              _api.restart(r['id'].toString()),
                                        );
                                      }
                                    },
                              child: const Text('Reiniciar reto'),
                            ),
                        ],
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),
  );
}
