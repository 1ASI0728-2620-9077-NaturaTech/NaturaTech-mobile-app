import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import '../../../core/constants/api_constants.dart';
import '../../../core/services/service_locator.dart';

class GardenWeather extends StatefulWidget {
  const GardenWeather({super.key});
  @override
  State<GardenWeather> createState() => _GardenWeatherState();
}

class _GardenWeatherState extends State<GardenWeather> {
  late Future<Map<String, dynamic>> _weather;
  @override
  void initState() {
    super.initState();
    _weather = _load();
  }

  Future<Map<String, dynamic>> _load() async {
    final response = await sl<Dio>().get(
      ApiConstants.weather,
      queryParameters: {'city': 'Lima'},
    );
    return response.data is String
        ? jsonDecode(response.data) as Map<String, dynamic>
        : Map<String, dynamic>.from(response.data as Map);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>>(
    future: _weather,
    builder: (context, snapshot) {
      final main = snapshot.data?['main'] as Map?;
      final temperature = main?['temp'];
      return Card(
        elevation: 0,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: ListTile(
          leading: Icon(
            Icons.cloud_outlined,
            color: Theme.of(context).colorScheme.primary,
          ),
          title: Text(
            snapshot.connectionState == ConnectionState.waiting
                ? 'Consultando clima de Lima…'
                : snapshot.hasError
                ? 'Clima de Lima no disponible'
                : 'Lima · ${temperature is num ? temperature.toStringAsFixed(1) : '—'} °C',
          ),
          subtitle: main?['humidity'] != null
              ? Text('Humedad ambiental: ${main!['humidity']} %')
              : null,
          trailing: snapshot.hasError
              ? IconButton(
                  tooltip: 'Reintentar clima',
                  onPressed: () => setState(() => _weather = _load()),
                  icon: const Icon(Icons.refresh),
                )
              : null,
        ),
      );
    },
  );
}
