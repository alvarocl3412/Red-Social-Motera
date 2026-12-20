import 'package:flutter_test/flutter_test.dart';
import 'package:rodada/data/media_route.dart';

const r2 =
    'https://abc.r2.cloudflarestorage.com/rodada-media/u/u1/post_photo/a%20b.jpg'
    '?X-Amz-Date=20261220T160000Z&X-Amz-Expires=7200&X-Amz-Signature=xyz';

void main() {
  setUp(MediaRoute.reset);

  test('R2 link is rewritten to /media keeping the signature', () {
    expect(
      MediaRoute.viaApi(r2),
      'https://rodada-api.pages.dev/media/u/u1/post_photo/a%20b.jpg'
      '?X-Amz-Date=20261220T160000Z&X-Amz-Expires=7200&X-Amz-Signature=xyz',
    );
  });

  test('Direct while R2 answers, via API once it is blocked', () async {
    MediaRoute.canReach = (_) async => true;
    expect(await MediaRoute.resolve(r2), r2);
    expect(MediaRoute.current(r2), r2);

    MediaRoute.canReach = (_) async => false;
    expect(
      await MediaRoute.resolve(r2),
      startsWith('https://rodada-api.pages.dev/media/'),
    );
    expect(MediaRoute.blocked, isTrue);
    // Mientras dura el bloqueo no se vuelve a probar R2.
    MediaRoute.canReach = (_) async => throw StateError('no debería probar');
    expect(
      MediaRoute.current(r2),
      startsWith('https://rodada-api.pages.dev/media/'),
    );
    expect(
      await MediaRoute.resolve(r2),
      startsWith('https://rodada-api.pages.dev/media/'),
    );
  });

  test('Links that are not R2 are left alone', () async {
    MediaRoute.markBlocked();
    const other = 'https://rodada-api.pages.dev/media/u/x.jpg?e=1&s=2';
    expect(MediaRoute.current(other), other);
    expect(await MediaRoute.resolve(other), other);
  });
}
