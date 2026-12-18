import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';

import 'api_client.dart';
import 'push_service.dart';
import 'session.dart';
import 'uploads.dart';

/// Resultado de iniciar sesión (con correo y contraseña o con Google).
enum LoginOutcome {
  /// La cuenta existe y tiene perfil en MotoVerse: ir al inicio.
  ok,

  /// Correo o contraseña incorrectos (o la cuenta no existe).
  badCredentials,

  /// La cuenta de Firebase existe pero aún no tiene perfil en MotoVerse.
  notRegistered,

  /// El usuario cerró la ventana de Google: no se muestra ningún error.
  cancelled,
}

/// Error que se enseña tal cual al usuario (red, baneo, App Check…).
class LoginFailure implements Exception {
  const LoginFailure(this.message);
  final String message;

  @override
  String toString() => message;
}

typedef GoogleSignInFn = Future<LoginOutcome> Function();

typedef EmailSignIn =
    Future<LoginOutcome> Function(String email, String password);

const _badCredentialsCodes = {
  'invalid-credential',
  'user-not-found',
  'wrong-password',
  'invalid-email',
  'INVALID_LOGIN_CREDENTIALS',
};

/// 1. Firebase Auth comprueba el correo y la contraseña.
/// 2. La API (GET /v1/me) dice si ya existe el perfil de MotoVerse.
Future<LoginOutcome> signInWithEmail(String email, String password) async {
  try {
    await FirebaseAuth.instance.signInWithEmailAndPassword(
      email: email,
      password: password,
    );
  } on FirebaseAuthException catch (e) {
    if (_badCredentialsCodes.contains(e.code)) {
      return LoginOutcome.badCredentials;
    }
    throw LoginFailure(_authErrorMessage(e.code));
  }

  return _checkProfile();
}

/// Firebase manda el correo con el enlace para poner una contraseña nueva.
/// Si el correo no tiene cuenta no se dice (para no revelar quién está
/// registrado): solo fallan el formato y el exceso de intentos.
Future<void> sendPasswordReset(String email) async {
  try {
    await FirebaseAuth.instance.setLanguageCode('es');
    await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
  } on FirebaseAuthException catch (e) {
    if (e.code == 'user-not-found') return;
    throw LoginFailure(switch (e.code) {
      'invalid-email' => 'Ese correo no es válido.',
      'too-many-requests' ||
      'network-request-failed' ||
      'user-disabled' => _authErrorMessage(e.code),
      _ => 'No se ha podido enviar el correo. Inténtalo de nuevo.',
    });
  }
}

/// Cliente web OAuth del proyecto rodada-moto (client_type 3 en
/// google-services.json). Google lo necesita para emitir el idToken.
const _googleServerClientId =
    '49235075013-jlnk8f0nt18v4cn5h34tgg4qv3o118fs.apps.googleusercontent.com';

bool _googleReady = false;

/// 1. Google muestra sus cuentas y devuelve un idToken.
/// 2. Con él se entra en Firebase Auth.
/// 3. La API (GET /v1/me) dice si ya existe el perfil de MotoVerse.
Future<LoginOutcome> signInWithGoogle() async {
  final google = GoogleSignIn.instance;
  final GoogleSignInAccount account;
  try {
    if (!_googleReady) {
      await google.initialize(serverClientId: _googleServerClientId);
      _googleReady = true;
    }
    account = await google.authenticate();
  } on GoogleSignInException catch (e) {
    if (e.code == GoogleSignInExceptionCode.canceled ||
        e.code == GoogleSignInExceptionCode.interrupted) {
      return LoginOutcome.cancelled;
    }
    throw const LoginFailure(
      'No se ha podido entrar con Google. Inténtalo de nuevo.',
    );
  }

  final idToken = account.authentication.idToken;
  if (idToken == null) {
    throw const LoginFailure(
      'Google no ha devuelto tus datos. Inténtalo de nuevo.',
    );
  }
  try {
    await FirebaseAuth.instance.signInWithCredential(
      GoogleAuthProvider.credential(idToken: idToken),
    );
  } on FirebaseAuthException catch (e) {
    await google.signOut();
    throw LoginFailure(_authErrorMessage(e.code));
  }
  return _checkProfile();
}

/// Nombre de la cuenta de Firebase (el de Google), para rellenar el registro.
String? get currentDisplayName =>
    FirebaseAuth.instance.currentUser?.displayName;

/// Cierra la sesión en Firebase y en Google.
Future<void> signOut() async {
  await Push.stop();
  Session.clear();
  await FirebaseAuth.instance.signOut();
  if (_googleReady) await GoogleSignIn.instance.signOut();
  // Otra vez al final: si alguna pantalla pidió el perfil mientras se cerraba
  // la sesión, se habría vuelto a cargar el de la cuenta que se va.
  Session.clear();
}

/// Borra mi cuenta: todo en la API (DELETE /v1/me) y el usuario de Firebase.
/// Si Firebase pide volver a entrar para borrarlo, se cierra la sesión igual:
/// el perfil ya no existe y esa cuenta tendría que registrarse de nuevo.
Future<void> deleteAccount() async {
  await ApiClient.instance.delete('/v1/me');
  try {
    await FirebaseAuth.instance.currentUser?.delete();
  } catch (_) {}
  await signOut();
}

/// Al abrir la app: si ya había una sesión de Firebase y el perfil carga,
/// devuelve true y se puede entrar directo sin pasar por el login. Ante
/// cualquier fallo (sin sesión, sin perfil, sin red) devuelve false y se
/// enseña el login, sin cerrar la sesión.
Future<bool> resumeSession() async {
  try {
    if (FirebaseAuth.instance.currentUser == null) return false;
    final me = await ApiClient.instance.getMe().timeout(
      const Duration(seconds: 12),
    );
    Session.clear();
    Session.set(Me.fromJson(me));
    return true;
  } catch (_) {
    return false;
  }
}

Future<LoginOutcome> _checkProfile() async {
  try {
    Session.clear();
    Session.set(Me.fromJson(await ApiClient.instance.getMe()));
    return LoginOutcome.ok;
  } on ApiException catch (e) {
    if (e.code == 'NOT_REGISTERED') return LoginOutcome.notRegistered;
    // Baneo, App Check, red… Se cierra la sesión para no dejarla a medias.
    await signOut();
    throw LoginFailure(e.message);
  }
}

String _authErrorMessage(String code) {
  switch (code) {
    case 'user-disabled':
      return 'Esta cuenta está desactivada.';
    case 'too-many-requests':
      return 'Demasiados intentos. Espera unos minutos y vuelve a probar.';
    case 'network-request-failed':
      return 'Sin conexión. Revisa tu internet e inténtalo de nuevo.';
    default:
      return 'No se ha podido iniciar sesión. Inténtalo de nuevo.';
  }
}

// ---------------------------------------------------------------------------
// Crear cuenta
// ---------------------------------------------------------------------------

/// Fallo al crear la cuenta. [field] dice qué campo marcar en rojo.
class SignUpFailure implements Exception {
  const SignUpFailure(this.message, {this.field});

  final String message;

  /// 'email', 'password', 'username', 'birth' o null (mensaje general).
  final String? field;

  @override
  String toString() => message;
}

typedef CreateEmailAccount =
    Future<void> Function(String email, String password);

/// Paso 1 (solo con correo): crea la cuenta en Firebase y manda el correo
/// de verificación. Si ya se creó antes (el usuario volvió atrás), no hace nada.
Future<void> createEmailAccount(String email, String password) async {
  final current = FirebaseAuth.instance.currentUser;
  if (current != null && current.email == email) return;
  try {
    final cred = await FirebaseAuth.instance.createUserWithEmailAndPassword(
      email: email,
      password: password,
    );
    try {
      await cred.user?.sendEmailVerification();
    } catch (_) {
      // Si falla el correo, la cuenta sigue creada; se puede reenviar luego.
    }
  } on FirebaseAuthException catch (e) {
    switch (e.code) {
      case 'email-already-in-use':
        throw const SignUpFailure(
          'Ese correo ya tiene cuenta. Inicia sesión.',
          field: 'email',
        );
      case 'invalid-email':
        throw const SignUpFailure('Ese correo no es válido.', field: 'email');
      case 'weak-password':
        throw const SignUpFailure(
          'Esa contraseña es demasiado débil.',
          field: 'password',
        );
      default:
        throw SignUpFailure(_authErrorMessage(e.code));
    }
  }
}

/// Datos de los pasos 2 y 3 para crear el perfil en la API.
class SignUpProfile {
  const SignUpProfile({
    required this.displayName,
    required this.username,
    required this.birthDate,
    required this.provinceId,
    this.isPrivate = false,
    this.tagSlugs = const [],
    this.avatar,
  });

  final String displayName;
  final String username;
  final DateTime birthDate;
  final int provinceId;
  final bool isPrivate;
  final List<String> tagSlugs;

  /// Foto de perfil (JPEG) elegida en el paso 2; se sube al crear el perfil.
  final Uint8List? avatar;

  SignUpProfile copyWith({bool? isPrivate, List<String>? tagSlugs}) =>
      SignUpProfile(
        displayName: displayName,
        username: username,
        birthDate: birthDate,
        provinceId: provinceId,
        isPrivate: isPrivate ?? this.isPrivate,
        tagSlugs: tagSlugs ?? this.tagSlugs,
        avatar: avatar,
      );

  String get birthDateIso =>
      '${birthDate.year.toString().padLeft(4, '0')}-'
      '${birthDate.month.toString().padLeft(2, '0')}-'
      '${birthDate.day.toString().padLeft(2, '0')}';
}

typedef RegisterProfile = Future<void> Function(SignUpProfile profile);

/// Paso 3: crea el perfil (POST /v1/auth/register) y guarda las etiquetas.
Future<void> registerProfile(SignUpProfile p) async {
  final api = ApiClient.instance;
  try {
    await api.post('/v1/auth/register', {
      'username': p.username,
      'display_name': p.displayName,
      'birth_date': p.birthDateIso,
      'is_private': p.isPrivate,
      'province_id': p.provinceId,
    });
    // Cuenta nueva: fuera cualquier perfil de la cuenta anterior.
    Session.clear();
  } on ApiException catch (e) {
    switch (e.code) {
      case 'ALREADY_REGISTERED':
        Session.clear();
        break; // Ya tenía perfil: seguimos como si se hubiera creado.
      case 'USERNAME_TAKEN':
        throw const SignUpFailure(
          'Ese nombre de usuario ya está cogido. Elige otro.',
          field: 'username',
        );
      case 'UNDER_16':
        throw const SignUpFailure(
          'Tienes que tener al menos 16 años.',
          field: 'birth',
        );
      default:
        throw SignUpFailure(e.message);
    }
  }

  // La foto y las etiquetas van aparte: si fallan, el perfil ya está creado
  // y se pueden poner luego desde el perfil.
  final avatar = p.avatar;
  if (avatar != null) {
    try {
      final key = await Uploads.upload('avatar', avatar);
      await api.patch('/v1/me', {'avatar_key': key});
      Session.clear();
      Session.me().ignore();
    } catch (_) {}
  }

  // Las etiquetas van aparte. Si fallan, el perfil ya está creado y se
  // pueden elegir luego desde el perfil: no se bloquea el registro.
  if (p.tagSlugs.isEmpty) return;
  try {
    final tags = await api.get('/v1/tags');
    final ids = [
      for (final t in (tags['items'] as List? ?? const []))
        if (t is Map && p.tagSlugs.contains(t['slug'])) t['id'],
    ];
    if (ids.isNotEmpty) await api.put('/v1/me/tags', {'tag_ids': ids});
  } catch (_) {}
}
