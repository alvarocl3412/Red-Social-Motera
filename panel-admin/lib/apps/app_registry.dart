import 'package:flutter/material.dart';

/// Una app móvil que se gestiona desde el panel. Para añadir otra en el
/// futuro basta con añadirla a [managedApps].
class ManagedApp {
  const ManagedApp({
    required this.id,
    required this.name,
    required this.description,
    required this.icon,
    required this.color,
    required this.apiBaseUrl,
    required this.androidPackage,
    required this.admobPublisherId,
    required this.admobAppId,
    required this.githubRepo,
    required this.appFolder,
  });

  final String id;
  final String name;
  final String description;
  final IconData icon;
  final Color color;

  /// API propia de la app (endpoints /admin/v1/...).
  final String apiBaseUrl;

  /// Paquete de Android en Google Play.
  final String androidPackage;

  /// Cuenta de AdMob («pub-…») y app dentro de ella («ca-app-pub-…~…»).
  final String admobPublisherId;
  final String admobAppId;

  /// Repositorio de GitHub («usuario/repo») donde se compila la app.
  final String githubRepo;

  /// Carpeta del proyecto Flutter dentro del repositorio.
  final String appFolder;
}

/// Solo para probar el panel contra la API en local:
/// `flutter run -d windows --dart-define=PANEL_API_URL=http://localhost:8787`
const _apiOverride = String.fromEnvironment('PANEL_API_URL');

const managedApps = [
  ManagedApp(
    id: 'rodada',
    name: 'MotoVerse',
    description: 'La red social de los moteros',
    icon: Icons.two_wheeler,
    color: Color(0xFFFF7A2F),
    apiBaseUrl: _apiOverride == '' ? 'https://rodada-api.pages.dev' : _apiOverride,
    androidPackage: 'com.rodada.rodada',
    admobPublisherId: 'pub-3429970981330335',
    admobAppId: 'ca-app-pub-3429970981330335~3305323051',
    githubRepo: 'alvarocl3412/Red-Social-Motera',
    appFolder: 'app',
  ),
];
