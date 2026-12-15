import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'core/log.dart';
import 'core/theme.dart';
import 'screens/app_picker.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('es_ES');
  FlutterError.onError = (d) {
    FlutterError.presentError(d);
    OpLog.error('Error de la interfaz', d.exception);
  };
  OpLog.info('Panel abierto');
  runApp(const PanelApp());
}

class PanelApp extends StatelessWidget {
  const PanelApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Panel de administración',
    debugShowCheckedModeBanner: false,
    theme: panelTheme(),
    locale: const Locale('es', 'ES'),
    supportedLocales: const [Locale('es', 'ES')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: const AppPicker(),
  );
}
