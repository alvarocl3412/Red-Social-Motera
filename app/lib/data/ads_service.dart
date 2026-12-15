import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

/// Anuncios (AdMob): un vídeo con recompensa antes de generar una ruta.
///
/// En debug se usan los ID de prueba de Google (anuncios de ejemplo que no
/// pagan); en release, el bloque real de Android. iOS sigue con el de prueba.

/// Bloque «Generar ruta» (bonificado) de la cuenta de AdMob de MotoVerse. En
/// debug se usa siempre el de prueba, para no pulsar anuncios reales.
const _rewardedAndroidReal = String.fromEnvironment(
  'ADMOB_REWARDED_ANDROID',
  defaultValue: 'ca-app-pub-3429970981330335/2181436930',
);
const _rewardedAndroid = kDebugMode
    ? 'ca-app-pub-3940256099942544/5224354917' // prueba
    : _rewardedAndroidReal;
const _rewardedIos = String.fromEnvironment(
  'ADMOB_REWARDED_IOS',
  defaultValue: 'ca-app-pub-3940256099942544/1712485313', // prueba
);

/// Qué pasó con el vídeo.
enum AdResult {
  /// Lo vio entero: se gana la recompensa.
  rewarded,

  /// Lo cerró antes de tiempo.
  skipped,

  /// No había anuncio (sin red, sin consentimiento, sin inventario…).
  unavailable,
}

class Ads {
  Ads._();

  /// Los tests las sustituyen.
  static Future<AdResult> Function() showRewarded = _showRewarded;
  static void Function() preload = _preload;

  static bool _started = false;
  static Future<void>? _init;
  static RewardedAd? _ad;
  static Completer<RewardedAd?>? _loading;

  static bool get _supported =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  static String get _unitId => Platform.isIOS ? _rewardedIos : _rewardedAndroid;

  /// Al abrir la app: pide el consentimiento (RGPD, solo se muestra en la UE
  /// y la primera vez) y arranca AdMob. No bloquea nada si falla.
  static Future<void> init() => _init ??= _doInit();

  static Future<void> _doInit() async {
    if (!_supported) return;
    try {
      final info = Completer<void>();
      ConsentInformation.instance.requestConsentInfoUpdate(
        ConsentRequestParameters(),
        info.complete,
        (e) => info.complete(),
      );
      await info.future.timeout(const Duration(seconds: 10));
      final form = Completer<void>();
      ConsentForm.loadAndShowConsentFormIfRequired((_) => form.complete());
      await form.future;
    } catch (e) {
      debugPrint('Consentimiento de anuncios: $e');
    }
    await _start();
  }

  static Future<void> _start() async {
    if (_started) return;
    try {
      if (!await ConsentInformation.instance.canRequestAds()) return;
      await MobileAds.instance.initialize();
      _started = true;
    } catch (e) {
      debugPrint('AdMob no se pudo iniciar: $e');
    }
  }

  /// ¿Hay que enseñar «Privacidad de anuncios» en Ajustes? (solo en la UE).
  static Future<bool> privacyOptionsRequired() async {
    if (!_supported) return false;
    try {
      return await ConsentInformation.instance
              .getPrivacyOptionsRequirementStatus() ==
          PrivacyOptionsRequirementStatus.required;
    } catch (_) {
      return false;
    }
  }

  /// Vuelve a abrir el formulario de consentimiento para cambiar la elección.
  static Future<void> showPrivacyOptions() async {
    if (!_supported) return;
    final done = Completer<void>();
    ConsentForm.showPrivacyOptionsForm((_) => done.complete());
    await done.future;
    await _start();
  }

  static void _preload() {
    if (!_supported) return;
    unawaited(_load());
  }

  static Future<RewardedAd?> _load() async {
    if (_ad != null) return _ad;
    if (_loading != null) return _loading!.future;
    final c = _loading = Completer<RewardedAd?>();
    try {
      await init();
      if (!_started) {
        c.complete(null);
      } else {
        await RewardedAd.load(
          adUnitId: _unitId,
          request: const AdRequest(),
          rewardedAdLoadCallback: RewardedAdLoadCallback(
            onAdLoaded: (ad) {
              _ad = ad;
              c.complete(ad);
            },
            onAdFailedToLoad: (e) {
              debugPrint('Anuncio con recompensa: $e');
              c.complete(null);
            },
          ),
        );
      }
    } catch (e) {
      debugPrint('Anuncio con recompensa: $e');
      if (!c.isCompleted) c.complete(null);
    }
    final ad = await c.future;
    _loading = null;
    return ad;
  }

  static Future<AdResult> _showRewarded() async {
    if (!_supported) return AdResult.unavailable;
    final RewardedAd? ad;
    try {
      ad = await _load().timeout(const Duration(seconds: 8));
    } on TimeoutException {
      return AdResult.unavailable;
    }
    if (ad == null) return AdResult.unavailable;
    _ad = null; // cada anuncio se enseña una sola vez
    var earned = false;
    final closed = Completer<AdResult>();
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (ad) {
        ad.dispose();
        if (!closed.isCompleted) {
          closed.complete(earned ? AdResult.rewarded : AdResult.skipped);
        }
        _preload(); // el siguiente, listo para la próxima ruta
      },
      onAdFailedToShowFullScreenContent: (ad, e) {
        debugPrint('Anuncio con recompensa: $e');
        ad.dispose();
        if (!closed.isCompleted) closed.complete(AdResult.unavailable);
        _preload();
      },
    );
    await ad.show(onUserEarnedReward: (_, _) => earned = true);
    return closed.future;
  }
}
