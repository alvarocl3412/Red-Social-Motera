import '../users/users_api.dart';

DateTime? ts(Object? v) => v == null
    ? null
    : DateTime.fromMillisecondsSinceEpoch((v as num).toInt() * 1000);

int asInt(Object? v) => (v as num?)?.toInt() ?? 0;

/// Tipos de contenido que se pueden revisar desde el panel.
enum ContentKind {
  routes('routes', 'Rutas', 'ruta'),
  posts('posts', 'Publicaciones', 'publicación'),
  meetups('meetups', 'Quedadas', 'quedada');

  const ContentKind(this.api, this.title, this.one);
  final String api;
  final String title;
  final String one;
}

class Paged<T> {
  const Paged(this.total, this.items);
  final int total;
  final List<T> items;
}

class AdminCounts {
  const AdminCounts(this.openReports, this.newSuggestions);
  final int openReports;
  final int newSuggestions;
}

/// Una fila de contenido (los campos cambian según el tipo).
class ContentItem {
  ContentItem(this.kind, this.j);
  final ContentKind kind;
  final Map<String, dynamic> j;

  String get id => '${j['id']}';
  bool get hidden => j['is_hidden'] == 1 || j['is_hidden'] == true;
  DateTime? get createdAt => ts(j['created_at']);
  String get authorName => '${j['author_name'] ?? 'Cuenta borrada'}';
  String? get authorUsername => j['author_username'] as String?;
  int get openReports => asInt(j['open_reports']);

  /// Primera foto de una publicación (enlace firmado, caduca en 1–2 h).
  String? get photoUrl => j['photo_url'] as String?;

  String get title => switch (kind) {
    ContentKind.posts =>
      ((j['body'] as String?)?.trim().isNotEmpty ?? false)
          ? '${j['body']}'
          : (j['place_name'] as String?) ?? '(solo fotos)',
    _ => '${j['title']}',
  };

  /// Datos breves para la lista.
  String get summary => switch (kind) {
    ContentKind.routes => [
      if (j['distance_m'] != null)
        '${(asInt(j['distance_m']) / 1000).round()} km',
      _visibility(j['visibility']),
      switch (j['source']) {
        'recorded' => 'grabada',
        'generated' => 'generada',
        _ => 'manual',
      },
    ].join(' · '),
    ContentKind.posts => [
      '${asInt(j['like_count'])} me gusta',
      '${asInt(j['comment_count'])} comentarios',
      '${asInt(j['photo_count'])} fotos',
    ].join(' · '),
    ContentKind.meetups => [
      '${asInt(j['going_count'])} van',
      if (j['meeting_point_city'] != null) '${j['meeting_point_city']}',
      if (j['status'] == 'cancelled') 'cancelada',
      if (j['ended_at'] != null)
        'terminada'
      else if (j['started_at'] != null)
        'en curso',
    ].join(' · '),
  };
}

String _visibility(Object? v) => switch (v) {
  'private' => 'privada',
  'followers' => 'solo seguidores',
  _ => 'pública',
};

String visibilityLabel(Object? v) => _visibility(v);

class Report {
  Report(this.j);
  final Map<String, dynamic> j;

  String get id => '${j['id']}';
  String get targetType => '${j['target_type']}';
  String get targetId => '${j['target_id']}';
  String get reason => '${j['reason']}';
  String? get details => j['details'] as String?;
  String get status => '${j['status']}';
  DateTime? get createdAt => ts(j['created_at']);
  DateTime? get resolvedAt => ts(j['resolved_at']);
  String get reporterName => '${j['reporter_name'] ?? 'Cuenta borrada'}';
  String? get reporterUsername => j['reporter_username'] as String?;
  int get onTarget => asInt(j['reports_on_target']);
  String? get targetText => j['target_text'] as String?;
  bool get targetExists => j['target_exists'] == true;
  bool get targetHidden => j['target_hidden'] == true;
  Map<String, dynamic>? get owner =>
      (j['owner'] as Map?)?.cast<String, dynamic>();

  String get reasonLabel => switch (reason) {
    'spam' => 'Spam',
    'offensive' => 'Ofensivo',
    'violence' => 'Violencia',
    'nudity' => 'Desnudos',
    'dangerous_driving' => 'Conducción peligrosa',
    _ => 'Otro motivo',
  };

  String get typeLabel => switch (targetType) {
    'user' => 'Usuario',
    'post' => 'Publicación',
    'post_comment' => 'Comentario de publicación',
    'route' => 'Ruta',
    'meetup' => 'Quedada',
    'meetup_comment' => 'Comentario de quedada',
    'story' => 'Historia',
    'message' => 'Mensaje',
    'club' => 'Club',
    _ => targetType,
  };
}

class Suggestion {
  Suggestion(this.j);
  final Map<String, dynamic> j;

  String get id => '${j['id']}';
  String get category => '${j['category']}';
  String get body => '${j['body']}';
  String get status => '${j['status']}';
  String? get appVersion => j['app_version'] as String?;
  DateTime? get createdAt => ts(j['created_at']);
  String get userName => '${j['display_name'] ?? 'Cuenta borrada'}';
  String? get username => j['username'] as String?;

  String get categoryLabel => switch (category) {
    'bug' => 'Fallo',
    'other' => 'Otro',
    _ => 'Idea',
  };
}

/// Acciones de administrador sobre la API de la app.
class AdminApi {
  AdminApi(this.api);
  final UsersApi api;

  static String _qs(Map<String, String> m) => Uri(queryParameters: m).query;

  Future<AdminCounts> counts() async {
    final j = await api.request('GET', '/admin/v1/counts');
    return AdminCounts(asInt(j['open_reports']), asInt(j['new_suggestions']));
  }

  Future<Paged<ContentItem>> content(
    ContentKind kind, {
    String query = '',
    bool? hidden,
    int offset = 0,
  }) async {
    final j = await api.request(
      'GET',
      '/admin/v1/content/${kind.api}?${_qs({if (query.isNotEmpty) 'q': query, if (hidden != null) 'hidden': hidden ? '1' : '0', 'offset': '$offset', 'limit': '50'})}',
    );
    return Paged(asInt(j['total']), [
      for (final r in j['items'] as List)
        ContentItem(kind, (r as Map).cast<String, dynamic>()),
    ]);
  }

  Future<void> setHidden(String type, String id, bool hidden) => api.request(
    'POST',
    '/admin/v1/content/$type/$id/visibility',
    body: {'hidden': hidden},
  );

  Future<Paged<Report>> reports(String status, {int offset = 0}) async {
    final j = await api.request(
      'GET',
      '/admin/v1/reports?${_qs({'status': status, 'offset': '$offset', 'limit': '50'})}',
    );
    return Paged(asInt(j['total']), [
      for (final r in j['items'] as List)
        Report((r as Map).cast<String, dynamic>()),
    ]);
  }

  Future<void> resolve(String reportId, String action) => api.request(
    'POST',
    '/admin/v1/reports/$reportId/resolve',
    body: {'action': action},
  );

  Future<Map<String, dynamic>> ban(
    String userId,
    String reason, {
    String? reportId,
  }) => api.request(
    'POST',
    '/admin/v1/users/$userId/ban',
    body: {'reason': reason, if (reportId != null) 'report_id': reportId},
  );

  Future<void> unban(String userId) =>
      api.request('DELETE', '/admin/v1/users/$userId/ban');

  Future<Paged<Suggestion>> suggestions(String status, {int offset = 0}) async {
    final j = await api.request(
      'GET',
      '/admin/v1/suggestions?${_qs({'status': status, 'offset': '$offset', 'limit': '50'})}',
    );
    return Paged(asInt(j['total']), [
      for (final r in j['items'] as List)
        Suggestion((r as Map).cast<String, dynamic>()),
    ]);
  }

  Future<void> setSuggestion(String id, String status) => api.request(
    'POST',
    '/admin/v1/suggestions/$id/status',
    body: {'status': status},
  );

  /// Todos los datos de una ruta, publicación o quedada.
  Future<Map<String, dynamic>> contentDetail(ContentKind kind, String id) =>
      api.request('GET', '/admin/v1/content/${kind.api}/$id');

  Future<void> deleteContent(ContentKind kind, String id) =>
      api.request('DELETE', '/admin/v1/content/${kind.api}/$id');

  /// Borra la cuenta, todo su contenido y su usuario de Firebase.
  /// Devuelve si también se pudo borrar en Firebase.
  Future<bool> deleteUser(String id) async {
    final j = await api.request('DELETE', '/admin/v1/users/$id');
    return j['firebase_deleted'] == true;
  }

  Future<EmailSettings> emailSettings() async {
    final j = await api.request('GET', '/admin/v1/settings/email');
    return EmailSettings(
      j['email_to'] as String?,
      j['has_key'] == true,
      j['suggestions'] != false,
    );
  }

  Future<void> saveEmailSettings({
    String? emailTo,
    String? resendKey,
    bool? suggestions,
  }) => api.request(
    'PUT',
    '/admin/v1/settings/email',
    body: {
      'email_to': ?emailTo,
      'resend_key': ?resendKey,
      'suggestions': ?suggestions,
    },
  );

  Future<void> testEmail() => api.request('POST', '/admin/v1/settings/email/test');
}

class EmailSettings {
  const EmailSettings(this.emailTo, this.hasKey, this.suggestions);
  final String? emailTo;
  final bool hasKey;
  final bool suggestions;
}
