import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'data/ads_service.dart';
import 'data/share_links.dart';
import 'screens/intro_screen.dart';
import 'theme/app_theme.dart';

/// App Check en modo prueba también en la versión final. Solo para la APK que
/// se instala a mano (fuera de Google Play), donde Play Integrity no funciona:
/// `flutter build apk --release --dart-define=APPCHECK_DEBUG=true`.
/// La versión que se publique en Google Play se compila SIN esta opción.
/// Token de prueba fijo para esa APK (registrado en Firebase). Vacío = el SDK
/// genera uno y lo escribe en el log.
const _appCheckDebugToken = String.fromEnvironment('APPCHECK_DEBUG_TOKEN');

const _appCheckDebug = kDebugMode || bool.fromEnvironment('APPCHECK_DEBUG');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // La app tiene que pintarse siempre: si Firebase o App Check fallan o se
  // cuelgan, se arranca igual (las llamadas a la API darán error controlado).
  try {
    // Firebase lee su configuración de android/app/google-services.json.
    await Firebase.initializeApp().timeout(const Duration(seconds: 10));
    // App Check: la API solo acepta peticiones de la app oficial. En debug se
    // usa el proveedor de depuración (hay que registrar su token en la consola).
    await FirebaseAppCheck.instance
        .activate(
          providerAndroid: _appCheckDebug
              ? const AndroidDebugProvider(
                  debugToken: _appCheckDebugToken == ''
                      ? null
                      : _appCheckDebugToken,
                )
              : const AndroidPlayIntegrityProvider(),
          providerApple: _appCheckDebug
              ? const AppleDebugProvider()
              : const AppleDeviceCheckProvider(),
        )
        .timeout(const Duration(seconds: 10));
  } catch (e, st) {
    debugPrint('Firebase no se pudo iniciar: $e $st');
  }
  runApp(const RodadaApp());
  // Enlaces de compartir (/r, /p, /m) que abren la app.
  DeepLinks.start();
  // Consentimiento de anuncios (RGPD) y AdMob, sin esperar: la app ya se ve.
  Ads.init();
}

class RodadaApp extends StatelessWidget {
  const RodadaApp({super.key, this.theme});

  final ThemeData? theme;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MotoVerse',
      debugShowCheckedModeBanner: false,
      theme: theme ?? AppTheme.dark(),
      home: const IntroScreen(),
    );
  }
}
