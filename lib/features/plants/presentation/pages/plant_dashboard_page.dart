import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../blocs/plant_bloc.dart';
import '../blocs/plant_event.dart';
import '../blocs/plant_state.dart';
import '../widgets/plant_card.dart';
import 'add_plant_page.dart';
import '../../../../core/services/service_locator.dart';
import '../../../../core/services/session_manager.dart';
import '../../../profile/domain/repositories/profile_repository.dart';
import '../../../workspace/presentation/workspace_widgets.dart';
import '../../../workspace/presentation/garden_weather.dart';

class PlantDashboardPage extends StatefulWidget {
  const PlantDashboardPage({super.key});
  @override
  State<PlantDashboardPage> createState() => _PlantDashboardPageState();
}

class _PlantDashboardPageState extends State<PlantDashboardPage> {
  int? _profileId;
  String? _error;
  String _search = '';
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _error = null;
      _profileId = null;
    });
    try {
      final id = await sl<SessionManager>().getUserId();
      if (id == null) throw StateError('Session required');
      final profile = await sl<ProfileRepository>().getProfileByUserId(id);
      if (!mounted) return;
      setState(() => _profileId = profile.id);
      context.read<PlantBloc>().add(LoadPlants(profile.id));
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'No pudimos cargar tu jardín. Revisa tu conexión o vuelve a iniciar sesión.',
        );
      }
    }
  }

  Future<void> _add() async {
    if (_profileId == null) return;
    final created = await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => AddPlantPage(profileId: _profileId!)),
    );
    if (created == true && mounted) _load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Mi jardín'),
      actions: [
        IconButton(
          onPressed: _load,
          tooltip: 'Actualizar plantas',
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: _profileId == null ? null : _add,
      icon: const Icon(Icons.add),
      label: const Text('Nueva planta'),
    ),
    body: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Un espacio para\ncuidar lo que crece.',
                style: TextStyle(
                  fontSize: 29,
                  fontWeight: FontWeight.w700,
                  height: 1.15,
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Tus plantas, sus cuidados y un poco de naturaleza cada día.',
              ),
              const SizedBox(height: 20),
              TextField(
                onChanged: (v) =>
                    setState(() => _search = v.trim().toLowerCase()),
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Buscar en tu jardín',
                ),
              ),
            ],
          ),
        ),
        const GardenWeather(),
        if (_error != null) WorkspaceNotice(_error!, onRetry: _load),
        Expanded(
          child: BlocBuilder<PlantBloc, PlantState>(
            builder: (context, state) {
              if (_error != null) return const SizedBox.shrink();
              if (state is PlantError) {
                return Center(
                  child: WorkspaceNotice(state.message, onRetry: _load),
                );
              }
              if (_profileId == null || state is! PlantLoaded) {
                return const Center(child: CircularProgressIndicator());
              }
              if (state.plants.isEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.spa_outlined,
                          size: 72,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'Tu jardín empieza con una planta',
                          style: TextStyle(fontSize: 22),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Regístrala para organizar sus cuidados, consultar su salud y conectar un dispositivo.',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 20),
                        FilledButton.icon(
                          onPressed: _add,
                          icon: const Icon(Icons.add),
                          label: const Text('Agregar mi primera planta'),
                        ),
                      ],
                    ),
                  ),
                );
              }
              final plants = state.plants
                  .where(
                    (p) => '${p.name} ${p.species}'.toLowerCase().contains(
                      _search,
                    ),
                  )
                  .toList();
              if (plants.isEmpty) {
                return const Center(
                  child: Text(
                    'No encontramos plantas con ese nombre o especie.',
                  ),
                );
              }
              return RefreshIndicator(
                onRefresh: _load,
                child: LayoutBuilder(
                  builder: (context, constraints) => GridView.builder(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: constraints.maxWidth >= 700 ? 3 : 2,
                      mainAxisSpacing: 12,
                      crossAxisSpacing: 12,
                      mainAxisExtent: 250,
                    ),
                    itemCount: plants.length,
                    itemBuilder: (_, i) => PlantCard(plant: plants[i]),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    ),
  );
}
