import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:path_provider/path_provider.dart';
import 'package:win32/win32.dart';

/// Claves y credenciales del panel. Se cifran con DPAPI de Windows (solo tu
/// usuario de Windows en este PC puede descifrarlas) y se guardan en
/// %APPDATA%\com.rodada\panel_admin\claves.json. Nunca van al código ni al
/// repositorio. Cada PC las pide una vez.
class Secrets {
  Secrets._();

  /// Clave del panel en la API de la app (secreto ADMIN_PANEL_KEY del Worker).
  static String panelKey(String appId) => '$appId.panel_key';

  /// Cliente OAuth «App de escritorio» de Google Cloud (para AdMob).
  static const googleClientId = 'google.client_id';
  static const googleClientSecret = 'google.client_secret';

  /// Sesión de Google (token de actualización) para leer AdMob.
  static const googleCredentials = 'google.credentials';

  /// Token de GitHub con permiso para lanzar Actions en el repositorio.
  static const githubToken = 'github.token';

  /// Token de Cloudflare de solo lectura para ver el consumo de los límites.
  static const cloudflareToken = 'cloudflare.token';

  static Map<String, String>? _cache;

  static Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}${Platform.pathSeparator}claves.json');
  }

  static Future<Map<String, String>> _all() async {
    if (_cache != null) return _cache!;
    try {
      final f = await _file();
      if (await f.exists()) {
        _cache = (jsonDecode(await f.readAsString()) as Map)
            .cast<String, String>();
        return _cache!;
      }
    } catch (_) {}
    return _cache = {};
  }

  static Future<String?> read(String key) async {
    final enc = (await _all())[key];
    if (enc == null) return null;
    try {
      final v = utf8.decode(_dpapi(base64Decode(enc), protect: false));
      return v.isEmpty ? null : v;
    } catch (_) {
      return null; // de otro usuario u otro PC
    }
  }

  static Future<void> write(String key, String? value) async {
    final all = await _all();
    if (value == null || value.isEmpty) {
      all.remove(key);
    } else {
      all[key] = base64Encode(_dpapi(utf8.encode(value), protect: true));
    }
    final f = await _file();
    await f.parent.create(recursive: true);
    await f.writeAsString(jsonEncode(all), flush: true);
  }

  /// Cifra o descifra con la cuenta de Windows del usuario.
  static Uint8List _dpapi(List<int> data, {required bool protect}) {
    return using((arena) {
      final input = arena<CRYPT_INTEGER_BLOB>();
      final buf = arena<Uint8>(data.isEmpty ? 1 : data.length);
      buf.asTypedList(data.length).setAll(0, data);
      input.ref
        ..cbData = data.length
        ..pbData = buf;
      final output = arena<CRYPT_INTEGER_BLOB>();
      const flags = 0x1; // CRYPTPROTECT_UI_FORBIDDEN
      final ok = protect
          ? CryptProtectData(input, nullptr, nullptr, nullptr, nullptr, flags, output)
          : CryptUnprotectData(input, nullptr, nullptr, nullptr, nullptr, flags, output);
      if (ok == 0) {
        throw WindowsException(HRESULT_FROM_WIN32(GetLastError()));
      }
      final out = Uint8List.fromList(
        output.ref.pbData.asTypedList(output.ref.cbData),
      );
      LocalFree(output.ref.pbData);
      return out;
    });
  }
}
