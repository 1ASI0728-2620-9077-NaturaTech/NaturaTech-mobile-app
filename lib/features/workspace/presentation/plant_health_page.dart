import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../../core/services/service_locator.dart';
import '../../../core/services/workspace_api.dart';
import '../../plants/domain/models/plant.dart';
import 'workspace_widgets.dart';

class PlantHealthPage extends StatefulWidget {
  const PlantHealthPage({super.key});
  @override
  State<PlantHealthPage> createState() => _PlantHealthPageState();
}

class _PlantHealthPageState extends State<PlantHealthPage> {
  final _api = sl<WorkspaceApi>();
  List<Plant> _plants = [];
  List<Json> _analyses = [];
  final Map<String, ({Uint8List bytes, String name, int? plantId})> _photos =
      {};
  String? _error, _cursor, _filename, _key;
  Uint8List? _image;
  int? _plantId;
  bool _loading = true, _busy = false, _enabled = false, _polling = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    _timer?.cancel();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final capabilities = await _api.capabilities();
      final plants = await loadWorkspacePlants();
      final page = await _api.analyses();
      if (!mounted) return;
      setState(() {
        _plants = plants;
        _enabled = capabilities['plantAnalysis'] == true;
        _analyses = (page['items'] as List)
            .map((e) => Json.from(e as Map))
            .toList();
        _cursor = page['nextCursor']?.toString();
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
    if (_analyses.any((a) => ['QUEUED', 'PROCESSING'].contains(a['status']))) {
      _timer = Timer(const Duration(seconds: 4), _poll);
    }
  }

  Future<void> _poll() async {
    if (_polling) return;
    _polling = true;
    try {
      for (final a in List<Json>.from(_analyses)) {
        if (!['QUEUED', 'PROCESSING'].contains(a['status'])) continue;
        final next = await _api.analysis(a['id'].toString());
        if (!mounted) return;
        setState(() {
          final i = _analyses.indexWhere((item) => item['id'] == next['id']);
          if (i >= 0) _analyses[i] = next;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = workspaceError(e));
    } finally {
      _polling = false;
    }
    if (mounted) _schedulePoll();
  }

  Future<void> _pick(ImageSource source) async {
    try {
      final file = await ImagePicker().pickImage(source: source);
      if (file == null) return;
      if (await file.length() > 10 * 1024 * 1024) {
        throw ArgumentError('Selecciona una fotografía de hasta 10 MB.');
      }
      final extension = file.name.split('.').last.toLowerCase();
      if (!['jpg', 'jpeg', 'png', 'webp'].contains(extension)) {
        throw ArgumentError('Selecciona una imagen JPG, PNG o WebP.');
      }
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) throw ArgumentError('La fotografía está vacía.');
      if (mounted) {
        setState(() {
          _image = bytes;
          _filename = file.name;
          _key = WorkspaceApi.newKey();
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = workspaceError(e));
    }
  }

  Future<void> _submit() async {
    if (_image == null || _busy || !_enabled) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final job = await _api.submitImage(_image!, _filename!, _plantId, _key!);
      if (!mounted) return;
      setState(() {
        _photos[job['id'].toString()] = (
          bytes: _image!,
          name: _filename!,
          plantId: _plantId,
        );
        if (!_analyses.any((a) => a['id'] == job['id'])) {
          _analyses.insert(0, {...job, 'plantId': _plantId});
        }
        // A received job is never resubmitted automatically. A new explicit
        // analysis gets a new key; transport retries retain the current key.
        _key = WorkspaceApi.newKey();
      });
      _schedulePoll();
    } catch (e) {
      if (mounted) setState(() => _error = workspaceError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _more() async {
    if (_cursor == null || _busy) return;
    setState(() => _busy = true);
    try {
      final page = await _api.analyses(cursor: _cursor!);
      if (!mounted) return;
      setState(() {
        for (final item in page['items'] as List) {
          if (!_analyses.any((a) => a['id'] == item['id'])) {
            _analyses.add(Json.from(item as Map));
          }
        }
        _cursor = page['nextCursor']?.toString();
      });
      _schedulePoll();
    } catch (e) {
      if (mounted) setState(() => _error = workspaceError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(Json analysis) async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('¿Eliminar este análisis?'),
        content: const Text('Se eliminará del historial.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (accepted != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await _api.deleteAnalysis(analysis['id'].toString());
      if (mounted) {
        setState(() {
          _analyses.removeWhere((a) => a['id'] == analysis['id']);
          _photos.remove(analysis['id']);
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = workspaceError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Salud de plantas'),
      actions: [
        IconButton(
          onPressed: _busy ? null : _load,
          tooltip: 'Actualizar historial',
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
                const Text(
                  'Conoce lo que tus hojas cuentan',
                  style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Una fotografía puede ayudarte a reconocer señales y mejorar sus cuidados. La IA ofrece orientación y puede equivocarse.',
                ),
                const SizedBox(height: 20),
                if (_error != null) WorkspaceNotice(_error!, onRetry: _load),
                if (!_enabled && _error == null)
                  const WorkspaceNotice(
                    'El análisis de fotos aún no está habilitado en el servidor.',
                  ),
                PlantSelector(
                  plants: _plants,
                  value: _plantId,
                  onChanged: _busy
                      ? null
                      : (value) => setState(() {
                          _plantId = value;
                          if (_image != null) _key = WorkspaceApi.newKey();
                        }),
                ),
                const SizedBox(height: 16),
                Card(
                  elevation: 0,
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      children: [
                        if (_image != null)
                          ClipRRect(
                            borderRadius: BorderRadius.circular(16),
                            child: Image.memory(
                              _image!,
                              height: 190,
                              fit: BoxFit.contain,
                              errorBuilder: (_, e, s) => const Text(
                                'No se puede mostrar esta fotografía.',
                              ),
                            ),
                          )
                        else
                          Icon(
                            Icons.add_photo_alternate_outlined,
                            size: 64,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        const SizedBox(height: 12),
                        const Text('JPG, PNG o WebP · Hasta 10 MB'),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          children: [
                            OutlinedButton.icon(
                              onPressed: _enabled && !_busy
                                  ? () => _pick(ImageSource.gallery)
                                  : null,
                              icon: const Icon(Icons.photo_library_outlined),
                              label: const Text('Galería'),
                            ),
                            OutlinedButton.icon(
                              onPressed: _enabled && !_busy
                                  ? () => _pick(ImageSource.camera)
                                  : null,
                              icon: const Icon(Icons.camera_alt_outlined),
                              label: const Text('Cámara'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        FilledButton.icon(
                          onPressed: _enabled && !_busy && _image != null
                              ? _submit
                              : null,
                          icon: const Icon(Icons.auto_awesome),
                          label: Text(
                            _busy ? 'Procesando…' : 'Analizar fotografía',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                const Text(
                  'Tu historial',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                ),
                if (_analyses.isEmpty)
                  const WorkspaceNotice(
                    'Tu primer análisis empieza con una foto. Los resultados aparecerán aquí.',
                  ),
                ..._analyses.map(
                  (a) => Card(
                    elevation: 0,
                    child: ExpansionTile(
                      leading: Icon(
                        a['status'] == 'SUCCEEDED'
                            ? Icons.check_circle_outline
                            : Icons.eco_outlined,
                      ),
                      title: Text(
                        a['species']?.toString() ?? 'Análisis de planta',
                      ),
                      subtitle: Text(statusLabel(a['status'])),
                      childrenPadding: const EdgeInsets.all(16),
                      expandedCrossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (a['summary'] != null) Text(a['summary'].toString()),
                        if (a['errorCode'] != null)
                          Text(
                            'No pudimos completar el análisis. Puedes volver a enviar la fotografía.',
                          ),
                        if (_enabled &&
                            _photos.containsKey(a['id']) &&
                            ['FAILED', 'INCONCLUSIVE'].contains(a['status']))
                          TextButton.icon(
                            onPressed: _busy
                                ? null
                                : () {
                                    final photo = _photos[a['id']]!;
                                    setState(() {
                                      _image = photo.bytes;
                                      _filename = photo.name;
                                      _plantId = photo.plantId;
                                      _key = WorkspaceApi.newKey();
                                    });
                                    _submit();
                                  },
                            icon: const Icon(Icons.refresh),
                            label: const Text('Reintentar esta fotografía'),
                          ),
                        if ((a['observations'] as List? ?? []).isNotEmpty)
                          const Padding(
                            padding: EdgeInsets.only(top: 12),
                            child: Text(
                              'Observaciones',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ),
                        ...(a['observations'] as List? ?? []).map(
                          (v) => Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text('• $v'),
                          ),
                        ),
                        if ((a['recommendations'] as List? ?? []).isNotEmpty)
                          const Padding(
                            padding: EdgeInsets.only(top: 12),
                            child: Text(
                              'Próximos cuidados',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ),
                        ...(a['recommendations'] as List? ?? []).map(
                          (v) => Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text('• $v'),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: _busy ? null : () => _delete(a),
                          icon: const Icon(Icons.delete_outline),
                          label: const Text('Eliminar análisis'),
                        ),
                      ],
                    ),
                  ),
                ),
                if (_cursor != null)
                  TextButton(
                    onPressed: _busy ? null : _more,
                    child: const Text('Cargar más análisis'),
                  ),
                const SizedBox(height: 24),
              ],
            ),
          ),
  );
}
