import { createRemoteJWKSet, jwtVerify } from 'jose'
import type { Bindings } from '../env'
import { unauthorized } from './errors'

// Claves públicas de Google. jose las cachea en memoria del Worker.
const ID_TOKEN_JWKS = createRemoteJWKSet(
  new URL('https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com'),
)
const APP_CHECK_JWKS = createRemoteJWKSet(new URL('https://firebaseappcheck.googleapis.com/v1/jwks'))

export type FirebaseIdentity = { uid: string; email?: string; isDev: boolean }

/**
 * Verifica el ID token de Firebase Authentication (login con Google):
 * firma RS256 de Google, proyecto (aud), emisor (iss), caducidad y uid (sub).
 */
export async function verifyIdToken(token: string, env: Bindings): Promise<FirebaseIdentity> {
  // Solo en local: "dev:<uid>" para probar desde Swagger sin Firebase.
  if (env.DEV_AUTH === 'true' && token.startsWith('dev:')) {
    const uid = token.slice(4)
    if (!/^[A-Za-z0-9_-]{1,128}$/.test(uid)) throw unauthorized('Token de desarrollo no válido.')
    return { uid, isDev: true }
  }
  try {
    const { payload } = await jwtVerify(token, ID_TOKEN_JWKS, {
      algorithms: ['RS256'],
      issuer: `https://securetoken.google.com/${env.FIREBASE_PROJECT_ID}`,
      audience: env.FIREBASE_PROJECT_ID,
      clockTolerance: 30,
    })
    const nowS = Math.floor(Date.now() / 1000)
    if (!payload.sub || typeof payload.sub !== 'string' || payload.sub.length > 128) throw new Error('sub')
    if (typeof payload.auth_time !== 'number' || payload.auth_time > nowS + 30) throw new Error('auth_time')
    return { uid: payload.sub, email: payload.email as string | undefined, isDev: false }
  } catch {
    throw unauthorized('La sesión no es válida o ha caducado.')
  }
}

/** Verifica el token de Firebase App Check (la petición viene de la app oficial). */
export async function verifyAppCheckToken(token: string, env: Bindings): Promise<void> {
  try {
    await jwtVerify(token, APP_CHECK_JWKS, {
      algorithms: ['RS256'],
      issuer: `https://firebaseappcheck.googleapis.com/${env.FIREBASE_PROJECT_NUMBER}`,
      audience: `projects/${env.FIREBASE_PROJECT_NUMBER}`,
    })
  } catch {
    throw unauthorized('La petición no viene de la app oficial.')
  }
}
