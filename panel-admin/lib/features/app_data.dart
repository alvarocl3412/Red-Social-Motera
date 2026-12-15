import 'dart:async';

import 'package:flutter/foundation.dart';

import '../apps/app_registry.dart';
import '../core/log.dart';
import 'admob/admob_api.dart';
import 'users/users_api.dart';

/// Datos de una app y su refresco automático: usuarios cada minuto, AdMob
/// cada 15 minutos (sus datos van con retraso de todos modos).
class AppData extends ChangeNotifier {
  AppData(this.app)
    : users = UsersApi(app),
      admob = AdmobApi(app);

  final ManagedApp app;
  final UsersApi users;
  final AdmobApi admob;

  UserStats? userStats;
  ActivityStats? activity;
  Object? usersError;
  DateTime? usersAt;
  bool loadingUsers = false;

  /// Días de AdMob de los últimos ~2 años.
  List<AdDay>? adDays;
  Object? admobError;
  DateTime? admobAt;
  bool loadingAdmob = false;

  Timer? _usersTimer;
  Timer? _admobTimer;

  void start() {
    refreshUsers();
    refreshAdmob();
    _usersTimer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => refreshUsers(quiet: true),
    );
    _admobTimer = Timer.periodic(
      const Duration(minutes: 15),
      (_) => refreshAdmob(quiet: true),
    );
  }

  @override
  void dispose() {
    _usersTimer?.cancel();
    _admobTimer?.cancel();
    super.dispose();
  }

  Future<void> refreshAll() => Future.wait([refreshUsers(), refreshAdmob()]);

  Future<void> refreshUsers({bool quiet = false}) async {
    if (loadingUsers) return;
    loadingUsers = true;
    notifyListeners();
    try {
      final r = await Future.wait([users.users(), users.activity()]);
      userStats = r[0] as UserStats;
      activity = r[1] as ActivityStats;
      usersError = null;
      usersAt = DateTime.now();
      if (!quiet) OpLog.info('Usuarios de ${app.name} actualizados');
    } catch (e) {
      usersError = e;
      if (!quiet || usersAt != null) OpLog.error('Usuarios de ${app.name}', e);
    } finally {
      loadingUsers = false;
      notifyListeners();
    }
  }

  Future<void> refreshAdmob({bool quiet = false}) async {
    if (loadingAdmob) return;
    if (!await AdmobApi.isLoggedIn()) {
      admobError = const AdmobException(
        'Conecta tu cuenta de Google para ver los ingresos.',
        needsLogin: true,
      );
      notifyListeners();
      return;
    }
    loadingAdmob = true;
    notifyListeners();
    try {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      adDays = await admob.daily(
        today.subtract(const Duration(days: 730)),
        today,
      );
      admobError = null;
      admobAt = DateTime.now();
      if (!quiet) OpLog.info('Ingresos de AdMob de ${app.name} actualizados');
    } catch (e) {
      admobError = e;
      OpLog.error('AdMob de ${app.name}', e);
    } finally {
      loadingAdmob = false;
      notifyListeners();
    }
  }

  /// Suma de AdMob entre dos días (incluidos).
  AdDay adSum(DateTime from, DateTime to) {
    final out = AdDay(from);
    for (final d in adDays ?? const <AdDay>[]) {
      if (!d.day.isBefore(from) && !d.day.isAfter(to)) out.add(d);
    }
    return out;
  }
}
