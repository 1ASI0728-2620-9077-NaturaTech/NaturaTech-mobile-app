import 'package:flutter/material.dart';
import '../../../core/services/service_locator.dart';
import '../../../core/services/session_manager.dart';
import '../../plants/domain/models/plant.dart';
import '../../plants/domain/repositories/plant_repository.dart';
import '../../profile/domain/repositories/profile_repository.dart';

Future<List<Plant>> loadWorkspacePlants() async {
  final userId = await sl<SessionManager>().getUserId();
  if (userId == null) throw StateError('Session required');
  final profile = await sl<ProfileRepository>().getProfileByUserId(userId);
  final plants = await sl<PlantRepository>().getPlantsByProfile(profile.id);
  if (plants.any((plant) => plant.profileId != profile.id)) {
    throw StateError('Unexpected owner');
  }
  return plants;
}

class WorkspaceNotice extends StatelessWidget {
  final String text;
  final VoidCallback? onRetry;
  const WorkspaceNotice(this.text, {super.key, this.onRetry});
  @override
  Widget build(BuildContext context) => Card(
    elevation: 0,
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(text),
          if (onRetry != null)
            TextButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Reintentar'),
            ),
        ],
      ),
    ),
  );
}

class PlantSelector extends StatelessWidget {
  final List<Plant> plants;
  final int? value;
  final ValueChanged<int?>? onChanged;
  const PlantSelector({
    super.key,
    required this.plants,
    required this.value,
    required this.onChanged,
  });
  @override
  Widget build(BuildContext context) => DropdownButtonFormField<int>(
    key: ValueKey(value),
    initialValue: value,
    isExpanded: true,
    decoration: const InputDecoration(
      labelText: 'Tu planta',
      prefixIcon: Icon(Icons.eco_outlined),
    ),
    items: [
      const DropdownMenuItem<int>(value: null, child: Text('Consulta general')),
      ...plants.map(
        (p) => DropdownMenuItem(
          value: p.id,
          child: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ),
    ],
    onChanged: onChanged,
  );
}
