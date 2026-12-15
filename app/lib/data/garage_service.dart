import 'api_client.dart';
import 'feed_service.dart' show contentChanged, parseApiDate;
import 'users_service.dart' show thousands;

/// Una moto del garaje (GET /v1/users/{id}/motorcycles).
class Motorcycle {
  const Motorcycle({
    required this.id,
    required this.brand,
    required this.model,
    required this.isMain,
    required this.odometerKm,
    required this.rodadaKm,
    required this.createdAt,
    this.year,
    this.cc,
    this.description,
    this.photoUrl,
    this.photoId,
  });

  factory Motorcycle.fromJson(Map<String, dynamic> j) {
    final photos = (j['photos'] as List? ?? const [])
        .whereType<Map>()
        .where((p) => p['url'] is String)
        .toList();
    return Motorcycle(
      id: '${j['id']}',
      brand: '${j['brand'] ?? ''}',
      model: '${j['model'] ?? ''}',
      year: (j['year'] as num?)?.toInt(),
      cc: (j['displacement_cc'] as num?)?.toInt(),
      description: j['description'] as String?,
      isMain: j['is_main'] == true,
      odometerKm: (j['odometer_km'] as num?)?.toInt() ?? 0,
      rodadaKm: (j['total_km'] as num?)?.toDouble() ?? 0,
      photoUrl: photos.isEmpty ? null : photos.first['url'] as String,
      photoId: photos.isEmpty ? null : '${photos.first['id']}',
      createdAt: parseApiDate(j['created_at']),
    );
  }

  final String id;
  final String brand;
  final String model;
  final int? year;
  final int? cc;
  final String? description;
  final bool isMain;

  /// Lo que marca el cuentakilómetros (los que traía + los grabados).
  final int odometerKm;

  /// Solo los km grabados con MotoVerse con esta moto.
  final double rodadaKm;
  final String? photoUrl;

  /// Id de la foto principal (para cambiarla).
  final String? photoId;
  final DateTime createdAt;

  String get name => '$brand $model'.trim();

  /// «689 cc», o vacío si no se sabe.
  String get kind => cc == null ? '' : '$cc cc';

  /// Datos cortos para la tarjeta: año, km y desde cuándo está en el garaje.
  List<String> get chips => [
    if (year != null) '$year',
    '${thousands(odometerKm)} km',
    'Desde ${createdAt.year}',
  ];
}

/// Llamadas del garaje. Cada una es una variable para que los tests puedan
/// sustituirla.
class GarageApi {
  GarageApi._();

  /// Motos de un usuario: la principal primero.
  static Future<List<Motorcycle>> Function(String userId) list =
      (userId) async {
        final j = await ApiClient.instance.get('/v1/users/$userId/motorcycles');
        return [
          for (final m in (j['items'] as List? ?? const []))
            Motorcycle.fromJson(m as Map<String, dynamic>),
        ];
      };

  /// Añadir una moto. [data] lleva brand, model, year, displacement_cc,
  /// odometer_km e is_main.
  static Future<Motorcycle> Function(Map<String, Object?> data) create =
      (data) async {
        final m = Motorcycle.fromJson(
          await ApiClient.instance.post('/v1/me/motorcycles', data),
        );
        contentChanged.value++;
        return m;
      };

  /// Editar una moto: solo los campos que cambian.
  static Future<Motorcycle> Function(String id, Map<String, Object?> changes)
  update = (id, changes) async {
    final m = Motorcycle.fromJson(
      await ApiClient.instance.patch('/v1/me/motorcycles/$id', changes),
    );
    contentChanged.value++;
    return m;
  };

  static Future<void> Function(String id) delete = (id) async {
    await ApiClient.instance.delete('/v1/me/motorcycles/$id');
    contentChanged.value++;
  };

  /// Añade como foto principal una foto ya subida (purpose motorcycle_photo).
  static Future<Motorcycle> Function(String id, String key) addPhoto =
      (id, key) async => Motorcycle.fromJson(
        await ApiClient.instance.post('/v1/me/motorcycles/$id/photos', {
          'key': key,
          'position': 0,
        }),
      );

  static Future<void> Function(String id, String photoId) deletePhoto =
      (id, photoId) =>
          ApiClient.instance.delete('/v1/me/motorcycles/$id/photos/$photoId');
}
