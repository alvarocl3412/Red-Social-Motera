import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:rodada/data/session.dart';

void main() {
  tearDown(Session.clear);

  test('A profile load from the previous account does not come back', () async {
    final old = Completer<Me>();
    Session.clear();
    Session.loader = () => old.future;
    // Una pantalla pide el perfil justo mientras se cierra la sesión.
    final pending = Session.me();
    Session.clear();
    // Entro con la cuenta nueva.
    Session.set(const Me(id: 'nueva', username: 'nueva', name: 'Cuenta Nueva'));
    // La petición vieja termina tarde.
    old.complete(
      const Me(id: 'vieja', username: 'vieja', name: 'Cuenta Vieja'),
    );
    await pending;
    expect(Session.cached?.id, 'nueva');
  });

  test('After clearing, the next load is kept', () async {
    Session.clear();
    Session.loader = () async =>
        const Me(id: 'yo', username: 'yo', name: 'Yo Mismo');
    final me = await Session.me();
    expect(me.id, 'yo');
    expect(Session.cached?.id, 'yo');
  });
}
