import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import '../../../core/constants/api_constants.dart';
import '../../../core/services/service_locator.dart';
import '../../../core/services/session_manager.dart';
import '../../../core/services/workspace_api.dart';
import '../../profile/domain/repositories/profile_repository.dart';
import '../../iot/data/models/iot_node_dto.dart';
import '../../iot/domain/models/iot_node.dart';
import '../../iot/domain/repositories/iot_repository.dart';
import '../../iot/presentation/pages/iot_dashboard_page.dart';
import '../../plants/domain/models/plant.dart';
import 'workspace_widgets.dart';

class DevicesPage extends StatefulWidget {
  const DevicesPage({super.key});
  @override
  State<DevicesPage> createState() => _DevicesPageState();
}

class _DevicesPageState extends State<DevicesPage> {
  List<IotNode> _nodes = [];
  List<Plant> _plants = [];
  int? _profileId;
  String? _error;
  bool _loading = true, _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final user = await sl<SessionManager>().getUserId();
      if (user == null) throw StateError('Session required');
      final profile = await sl<ProfileRepository>().getProfileByUserId(user);
      final plants = await loadWorkspacePlants();
      List<IotNode> nodes = [];
      try {
        final response = await sl<Dio>().get(
          '${ApiConstants.iotNodes}/by-profile/${profile.id}',
        );
        nodes = (response.data as List)
            .map((n) => IotNodeDto.fromJson(Json.from(n as Map)))
            .toList();
      } on DioException catch (e) {
        if (e.response?.statusCode != 404) rethrow;
      }
      if (mounted) {
        setState(() {
          _profileId = profile.id;
          _plants = plants;
          _nodes = nodes;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = workspaceError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _link() async {
    if (_profileId == null || _plants.isEmpty) return;
    final code = TextEditingController();
    int? plantId = _plants.first.id;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('Vincular dispositivo'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: code,
                  decoration: const InputDecoration(
                    labelText: 'Código del nodo',
                  ),
                ),
                const SizedBox(height: 16),
                PlantSelector(
                  plants: _plants,
                  value: plantId,
                  onChanged: (v) => update(() => plantId = v),
                ),
                const SizedBox(height: 12),
                const Text('Vincular el nodo no inicia su simulador.'),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () {
                if (code.text.trim().isNotEmpty && plantId != null) {
                  Navigator.pop(context, true);
                }
              },
              child: const Text('Vincular'),
            ),
          ],
        ),
      ),
    );
    final nodeCode = code.text.trim();
    // The dialog route may still animate while its TextField is being removed.
    Future<void>.delayed(const Duration(milliseconds: 300), code.dispose);
    if (accepted != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await sl<IotRepository>().linkNode(nodeCode, plantId!, _profileId!);
      if (mounted) await _load();
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _unlink(IotNode node) async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('¿Desvincular dispositivo?'),
        content: const Text(
          'Si participa en un reto, el cambio de vínculo puede interrumpir su progreso.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Volver'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Desvincular'),
          ),
        ],
      ),
    );
    if (accepted != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await sl<IotRepository>().unlinkNode(node.nodeCode);
      if (mounted) await _load();
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Dispositivos')),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: !_busy && _plants.isNotEmpty ? _link : null,
      icon: const Icon(Icons.add),
      label: const Text('Vincular nodo'),
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
              children: [
                const Text(
                  'Tu jardín, conectado',
                  style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Consulta sensores y administra los dispositivos de tus plantas.',
                ),
                if (_error != null) WorkspaceNotice(_error!, onRetry: _load),
                if (_plants.isEmpty)
                  const WorkspaceNotice(
                    'Registra tu primera planta en Mi jardín para vincular un dispositivo.',
                  ),
                if (_nodes.isEmpty && _plants.isNotEmpty)
                  const WorkspaceNotice(
                    'Aún no tienes dispositivos. Vincula uno con su código para comenzar.',
                  ),
                ..._nodes.map((n) {
                  final matches = _plants.where((p) => p.id == n.plantId);
                  return Card(
                    elevation: 0,
                    child: ListTile(
                      contentPadding: const EdgeInsets.all(16),
                      leading: const Icon(Icons.sensors),
                      title: Text(n.nodeCode),
                      subtitle: Text(
                        matches.isEmpty
                            ? 'Sin planta vinculada'
                            : matches.first.name,
                      ),
                      onTap: n.plantId <= 0
                          ? null
                          : () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => IotDashboardPage(
                                  plantId: n.plantId,
                                  nodeCode: n.nodeCode,
                                  plantName: matches.isEmpty
                                      ? ''
                                      : matches.first.name,
                                ),
                              ),
                            ),
                      trailing: IconButton(
                        tooltip: 'Desvincular',
                        onPressed: !_busy && n.plantId > 0
                            ? () => _unlink(n)
                            : null,
                        icon: const Icon(Icons.link_off),
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),
  );
}
