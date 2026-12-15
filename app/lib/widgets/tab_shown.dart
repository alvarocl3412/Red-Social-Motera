import 'package:flutter/widgets.dart';

/// Señal que suena cada vez que el usuario entra en una pestaña (de la barra
/// de abajo o de las pestañas de dentro de una pantalla).
class ShownSignal extends ChangeNotifier {
  void fire() => notifyListeners();
}

/// Da a la pantalla de una pestaña su [ShownSignal]. Las pestañas siguen
/// vivas en un IndexedStack, así que sin esto no se enterarían de que se ha
/// vuelto a ellas y enseñarían datos viejos.
class TabShown extends InheritedWidget {
  const TabShown({super.key, required this.signal, required super.child});

  final ShownSignal signal;

  static ShownSignal? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TabShown>()?.signal;

  @override
  bool updateShouldNotify(TabShown old) => signal != old.signal;
}

/// Para el State de una pantalla que está dentro de una pestaña: llama a
/// [onShown] cada vez que se vuelve a entrar en ella, para pedir otra vez sus
/// datos a la API. Fuera de una pestaña (pantallas abiertas encima) no hace
/// nada.
mixin ReloadOnShow<T extends StatefulWidget> on State<T> {
  ShownSignal? _signal;

  /// Se vuelve a entrar en la pestaña: recarga sin dejar la pantalla vacía.
  void onShown();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = TabShown.maybeOf(context);
    if (s != _signal) {
      _signal?.removeListener(_shown);
      _signal = s?..addListener(_shown);
    }
  }

  void _shown() {
    if (mounted) onShown();
  }

  @override
  void dispose() {
    _signal?.removeListener(_shown);
    super.dispose();
  }
}

/// Señales de un grupo de pestañas (una por pestaña). Si la pantalla que
/// las tiene está a su vez dentro de una pestaña, al volver a ella avisa a
/// la pestaña interna que se está viendo.
mixin TabSignals<T extends StatefulWidget> on State<T>, ReloadOnShow<T> {
  late final List<ShownSignal> signals = List.generate(
    tabCount,
    (_) => ShownSignal(),
  );

  int get tabCount;

  /// Pestaña interna que se está viendo.
  int get currentTab;

  @override
  void onShown() => signals[currentTab].fire();

  /// Envuelve cada pestaña con su señal.
  List<Widget> wrapTabs(List<Widget> tabs) => [
    for (var i = 0; i < tabs.length; i++)
      TabShown(signal: signals[i], child: tabs[i]),
  ];

  @override
  void dispose() {
    for (final s in signals) {
      s.dispose();
    }
    super.dispose();
  }
}
