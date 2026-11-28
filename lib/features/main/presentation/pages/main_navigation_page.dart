import 'package:flutter/material.dart';
import '../../../plants/presentation/pages/plant_dashboard_page.dart';
import '../../../tasks/presentation/pages/calendar_tasks_page.dart';
import '../../../profile/presentation/pages/profile_page.dart';
import '../../../chatbot/presentation/pages/chatbot_page.dart';
import '../../../workspace/presentation/plant_health_page.dart';
import '../../../workspace/presentation/devices_page.dart';
import '../../../workspace/presentation/green_rewards_page.dart';

class MainNavigationPage extends StatefulWidget {
  const MainNavigationPage({super.key});
  @override
  State<MainNavigationPage> createState() => _MainNavigationPageState();
}

class _MainNavigationPageState extends State<MainNavigationPage> {
  int _index = 0;
  Widget _page() => switch (_index) {
    0 => const PlantDashboardPage(),
    1 => const CalendarTasksPage(),
    2 => const PlantHealthPage(),
    3 => const ChatbotPage(),
    _ => _more(),
  };

  Widget _more() => Scaffold(
    appBar: AppBar(title: const Text('Tu espacio PlantSync')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'Todo lo que hace crecer tu jardín',
          style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 24),
        _entry(
          Icons.sensors_outlined,
          'Dispositivos',
          'Sensores y nodos de tus plantas',
          const DevicesPage(),
        ),
        _entry(
          Icons.workspace_premium_outlined,
          'Medallas verdes',
          'Retos de cuidado de 30 días',
          const GreenRewardsPage(),
        ),
        _entry(
          Icons.person_outline,
          'Mi perfil',
          'Tu cuenta y recordatorios',
          const ProfilePage(),
        ),
      ],
    ),
  );

  Widget _entry(IconData icon, String title, String subtitle, Widget page) =>
      Card(
        elevation: 0,
        child: ListTile(
          contentPadding: const EdgeInsets.all(16),
          leading: Icon(icon),
          title: Text(title),
          subtitle: Text(subtitle),
          trailing: const Icon(Icons.chevron_right),
          onTap: () =>
              Navigator.push(context, MaterialPageRoute(builder: (_) => page)),
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
    body: _page(),
    bottomNavigationBar: NavigationBar(
      selectedIndex: _index,
      onDestinationSelected: (value) => setState(() => _index = value),
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.eco_outlined),
          selectedIcon: Icon(Icons.eco),
          label: 'Mi jardín',
        ),
        NavigationDestination(
          icon: Icon(Icons.event_outlined),
          selectedIcon: Icon(Icons.event),
          label: 'Cuidados',
        ),
        NavigationDestination(
          icon: Icon(Icons.health_and_safety_outlined),
          selectedIcon: Icon(Icons.health_and_safety),
          label: 'Salud',
        ),
        NavigationDestination(
          icon: Icon(Icons.auto_awesome_outlined),
          selectedIcon: Icon(Icons.auto_awesome),
          label: 'Asistente',
        ),
        NavigationDestination(
          icon: Icon(Icons.grid_view_outlined),
          selectedIcon: Icon(Icons.grid_view_rounded),
          label: 'Más',
        ),
      ],
    ),
  );
}
