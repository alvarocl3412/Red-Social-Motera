import 'package:flutter_test/flutter_test.dart';

import 'package:rodada/data/share_links.dart';
import 'package:rodada/widgets/report_sheet.dart';

void main() {
  const id = '01a27998-b037-7f1c-8abf-704600267e05';

  test('Los enlaces de compartir se leen bien', () {
    expect(parseShareLink(Uri.parse(routeLink(id))), (
      kind: ShareKind.route,
      id: id,
    ));
    expect(parseShareLink(Uri.parse(postLink(id)))?.kind, ShareKind.post);
    expect(parseShareLink(Uri.parse(meetupLink(id)))?.kind, ShareKind.meetup);
    // Otro dominio, otra ruta o un id raro no abren nada.
    expect(parseShareLink(Uri.parse('https://otro.com/r/$id')), isNull);
    expect(parseShareLink(Uri.parse('$shareBaseUrl/x/$id')), isNull);
    expect(parseShareLink(Uri.parse('$shareBaseUrl/r/../../v1')), isNull);
    expect(parseShareLink(Uri.parse('$shareBaseUrl/v1/health')), isNull);
  });

  test('Compartir una publicación lleva su enlace', () {
    final t = postShareText('Ana', 'ana', 'Qué curvas', id: id);
    expect(t, contains('Qué curvas'));
    expect(t, endsWith(postLink(id)));
    expect(ownPostShareText(null, id), postLink(id));
    expect(ownPostShareText(null, null), isNull);
  });
}
