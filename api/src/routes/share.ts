import { Hono } from 'hono'
import type { AppEnv } from '../env'
import { mediaUrl } from '../lib/media'
import { ipRateLimit } from '../middleware/security'
import type { Row } from '../lib/types'

/**
 * Enlaces para compartir: https://<dominio>/r/<id> (ruta), /p/<id> (publicación)
 * y /m/<id> (quedada). Con la app instalada, Android abre la app directamente
 * (App Links, ver /.well-known/assetlinks.json). Sin ella, se ve esta página
 * con una vista previa y el botón de Google Play.
 *
 * Solo se enseña contenido público: cuentas públicas, sin ocultar ni banear,
 * rutas y quedadas públicas y publicaciones fuera de clubes. Lo demás sale
 * como «no disponible», sin decir si existe.
 */

export const ANDROID_PACKAGE = 'com.rodada.rodada'
const PLAY_URL = `https://play.google.com/store/apps/details?id=${ANDROID_PACKAGE}`

/**
 * Huellas SHA-256 de los certificados que firman la app.
 * Falta la de la firma de Google Play: cuando la app esté en Play Console,
 * cópiala de «Integridad de la app → Firma de apps» y añádela aquí.
 */
const SIGNING_CERTS = [
  // Clave de subida (la que firma los .aab y las APK de release hechas en el PC)
  '01:19:EA:E9:18:10:24:BE:62:DD:84:A8:9C:C3:E1:FF:60:E8:66:2C:72:DE:31:43:33:65:4C:06:AE:15:53:17',
  // Clave de depuración del PC (flutter run), para probar los enlaces
  'A5:02:F6:B7:AE:CD:42:D2:4D:E2:E0:F0:29:75:41:6F:DC:18:B7:49:5D:EA:60:E5:53:4D:EF:64:F1:FF:D9:AA',
  // TODO: SHA-256 de la firma de apps de Google Play
]

const app = new Hono<AppEnv>()

app.get('/.well-known/assetlinks.json', (c) => {
  c.header('Cache-Control', 'public, max-age=3600')
  return c.json([
    {
      relation: ['delegate_permission/common.handle_all_urls'],
      target: { namespace: 'android_app', package_name: ANDROID_PACKAGE, sha256_cert_fingerprints: SIGNING_CERTS },
    },
  ])
})

for (const p of ['/r/*', '/p/*', '/m/*']) app.use(p, ipRateLimit)

const ID = /^[0-9a-f-]{36}$/i

/** Autor visible para cualquiera: cuenta pública y sin baneo en curso. */
const PUBLIC_AUTHOR = (alias: string) =>
  `${alias}.is_private = 0 AND (${alias}.banned_until IS NULL OR ${alias}.banned_until < unixepoch())`

app.get('/r/:id', async (c) => {
  const id = c.req.param('id')
  const r = ID.test(id)
    ? await c.env.DB.prepare(
        `SELECT r.title, r.description, r.distance_m, r.duration_s, r.origin_name, r.destination_name, a.display_name, a.username
         FROM routes r JOIN users a ON a.id = r.user_id
         WHERE r.id = ? AND r.visibility = 'public' AND r.is_hidden = 0 AND ${PUBLIC_AUTHOR('a')}`,
      )
        .bind(id)
        .first<Row>()
    : null
  if (!r) return notAvailable(c, 'ruta')
  const facts = [
    r.distance_m != null ? `${km(r.distance_m)} km` : null,
    r.duration_s != null ? hours(r.duration_s) : null,
    r.origin_name && r.destination_name && r.origin_name !== r.destination_name ? `${r.origin_name} → ${r.destination_name}` : r.origin_name,
  ].filter(Boolean)
  return page(c, {
    kind: 'Ruta',
    title: r.title,
    subtitle: `de ${r.display_name} (@${r.username})`,
    facts: facts as string[],
    text: r.description,
    image: null,
  })
})

app.get('/p/:id', async (c) => {
  const id = c.req.param('id')
  const p = ID.test(id)
    ? await c.env.DB.prepare(
        `SELECT p.body, p.place_name, a.display_name, a.username,
                (SELECT r2_key FROM post_photos f WHERE f.post_id = p.id ORDER BY position LIMIT 1) AS photo
         FROM posts p JOIN users a ON a.id = p.user_id
         WHERE p.id = ? AND p.is_hidden = 0 AND p.club_id IS NULL AND ${PUBLIC_AUTHOR('a')}`,
      )
        .bind(id)
        .first<Row>()
    : null
  if (!p) return notAvailable(c, 'publicación')
  return page(c, {
    kind: 'Publicación',
    title: `${p.display_name} en MotoVerse`,
    subtitle: `@${p.username}${p.place_name ? ` · ${p.place_name}` : ''}`,
    facts: [],
    text: p.body,
    image: await mediaUrl(c.env, new URL(c.req.url).origin, p.photo),
  })
})

app.get('/m/:id', async (c) => {
  const id = c.req.param('id')
  const m = ID.test(id)
    ? await c.env.DB.prepare(
        `SELECT m.title, m.description, m.starts_at, m.meeting_point_name, m.status, m.going_count, a.display_name, a.username
         FROM meetups m JOIN users a ON a.id = m.organizer_id
         LEFT JOIN clubs cl ON cl.id = m.club_id
         WHERE m.id = ? AND m.visibility = 'public' AND m.is_hidden = 0 AND (cl.id IS NULL OR cl.is_private = 0)
           AND ${PUBLIC_AUTHOR('a')}`,
      )
        .bind(id)
        .first<Row>()
    : null
  if (!m) return notAvailable(c, 'quedada')
  const when = new Intl.DateTimeFormat('es-ES', {
    weekday: 'long', day: 'numeric', month: 'long', hour: '2-digit', minute: '2-digit', timeZone: 'Europe/Madrid',
  }).format(new Date(m.starts_at * 1000))
  return page(c, {
    kind: m.status === 'cancelled' ? 'Quedada cancelada' : 'Quedada',
    title: m.title,
    subtitle: `organiza ${m.display_name} (@${m.username})`,
    facts: [when, m.meeting_point_name, `${m.going_count} ${m.going_count === 1 ? 'va' : 'van'}`],
    text: m.description,
    image: null,
  })
})

// ---------- Página ----------

const km = (m: number) => (Math.round(m / 100) / 10).toLocaleString('es-ES')
const hours = (s: number) => {
  const min = Math.round(s / 60)
  return min < 60 ? `${min} min` : `${Math.floor(min / 60)} h ${String(min % 60).padStart(2, '0')} min`
}

const esc = (s: unknown) =>
  String(s ?? '').replace(/[&<>"']/g, (ch) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[ch]!)

const clip = (s: string, n: number) => (s.length > n ? `${s.slice(0, n - 1).trimEnd()}…` : s)

type PageData = { kind: string; title: string; subtitle: string; facts: string[]; text: string | null; image: string | null }

function page(c: any, d: PageData, status = 200) {
  const url = c.req.url
  const description = clip([d.subtitle, ...d.facts, d.text ?? ''].filter(Boolean).join(' · '), 200)
  // Si el enlace se abre dentro de otra app (WhatsApp, Instagram…), este botón
  // pide a Android que abra MotoVerse; si no está instalada, va a Google Play.
  const intent = `intent://${new URL(url).host}${new URL(url).pathname}#Intent;scheme=https;package=${ANDROID_PACKAGE};S.browser_fallback_url=${encodeURIComponent(PLAY_URL)};end`
  const html = `<!DOCTYPE html>
<html lang="es">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${esc(d.title)} · MotoVerse</title>
<meta name="description" content="${esc(description)}">
<meta property="og:site_name" content="MotoVerse">
<meta property="og:type" content="website">
<meta property="og:title" content="${esc(d.title)}">
<meta property="og:description" content="${esc(description)}">
<meta property="og:url" content="${esc(url)}">
${d.image ? `<meta property="og:image" content="${esc(d.image)}">\n<meta name="twitter:card" content="summary_large_image">` : '<meta name="twitter:card" content="summary">'}
<meta name="robots" content="noindex">
<style>
  *{box-sizing:border-box} body{margin:0;background:#0F1115;color:#F3F4F6;font:16px/1.45 system-ui,-apple-system,Segoe UI,Roboto,sans-serif}
  main{max-width:520px;margin:0 auto;padding:28px 20px 40px}
  .brand{font-weight:800;letter-spacing:.06em;color:#FF7A2F;font-size:15px}
  .card{background:#1A1D23;border-radius:18px;overflow:hidden;margin-top:18px}
  .card img{display:block;width:100%;max-height:420px;object-fit:cover}
  .body{padding:18px}
  .kind{color:#FF7A2F;font-size:12px;font-weight:700;text-transform:uppercase;letter-spacing:.08em}
  h1{font-size:22px;margin:6px 0 2px} .sub{color:#A1A7B3;font-size:14px}
  ul{list-style:none;padding:0;margin:12px 0 0;display:flex;flex-wrap:wrap;gap:8px}
  li{background:#2A2E36;border-radius:999px;padding:4px 10px;font-size:13px}
  p{white-space:pre-line;margin:14px 0 0}
  .btn{display:block;text-align:center;text-decoration:none;font-weight:700;border-radius:999px;padding:14px;margin-top:14px}
  .main{background:#FF7A2F;color:#0F1115} .alt{border:1.5px solid #2A2E36;color:#F3F4F6}
  .note{color:#A1A7B3;font-size:13px;text-align:center;margin-top:18px}
</style>
</head>
<body>
<main>
  <div class="brand">MOTOVERSE</div>
  <div class="card">
    ${d.image ? `<img src="${esc(d.image)}" alt="">` : ''}
    <div class="body">
      <div class="kind">${esc(d.kind)}</div>
      <h1>${esc(d.title)}</h1>
      <div class="sub">${esc(d.subtitle)}</div>
      ${d.facts.length ? `<ul>${d.facts.map((f) => `<li>${esc(f)}</li>`).join('')}</ul>` : ''}
      ${d.text ? `<p>${esc(clip(d.text, 600))}</p>` : ''}
    </div>
  </div>
  <a class="btn main" href="${esc(intent)}">Abrir en la app</a>
  <a class="btn alt" href="${PLAY_URL}">Descargar MotoVerse en Google Play</a>
  <div class="note">MotoVerse, la red social motera: rutas, quedadas y moteros cerca de ti.</div>
</main>
</body>
</html>`
  c.header('Content-Security-Policy', "default-src 'none'; style-src 'unsafe-inline'; img-src https:; frame-ancestors 'none'")
  c.header('Cache-Control', status === 200 ? 'public, max-age=300' : 'no-store')
  return c.html(html, status)
}

function notAvailable(c: any, what: string) {
  return page(
    c,
    {
      kind: 'MotoVerse',
      title: `Esta ${what} no está disponible`,
      subtitle: 'Puede que sea privada o que se haya borrado.',
      facts: [],
      text: 'Si tienes MotoVerse, ábrela en la app para verla si tienes acceso.',
      image: null,
    },
    404,
  )
}

export default app
