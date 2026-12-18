// Prueba rápida de la API en local. Uso:
//   1) npx wrangler d1 migrations apply rodada --local
//   2) npx wrangler dev        (con .dev.vars: DEV_AUTH=true, APP_CHECK_REQUIRED=false)
//   3) node scripts/smoke-test.mjs
// Opcional: ADMIN_UID=<uid> para probar la administración (ese usuario debe tener is_admin = 1).
const BASE = process.env.BASE ?? 'http://127.0.0.1:8787'
const run = Date.now().toString(36)
let passed = 0
let failed = 0

async function call(uid, method, path, body, expect = [200, 201, 204]) {
  const res = await fetch(BASE + path, {
    method,
    headers: { ...(uid ? { Authorization: `Bearer dev:${uid}` } : {}), ...(body ? { 'Content-Type': 'application/json' } : {}) },
    body: body ? JSON.stringify(body) : undefined,
  })
  const text = await res.text()
  const data = text ? JSON.parse(text) : null
  const ok = (Array.isArray(expect) ? expect : [expect]).includes(res.status)
  if (ok) passed++
  else {
    failed++
    console.log(`✗ ${method} ${path} → ${res.status} (esperado ${expect})`, JSON.stringify(data).slice(0, 300))
  }
  return data
}

async function upload(uid, purpose, contentType = 'image/jpeg') {
  const t = await call(uid, 'POST', '/v1/uploads', { purpose, content_type: contentType, size_bytes: 1000 })
  const put = await fetch(t.upload_url, { method: 'PUT', headers: t.headers, body: new Uint8Array(1000) })
  if (!put.ok) throw new Error('upload failed ' + put.status)
  return t.key
}

const A = `ana${run}`, B = `bea${run}`, C = `carla${run}`
const inFuture = Math.floor(Date.now() / 1000) + 7 * 86400

// --- Sin sesión y registro ---
await call(null, 'GET', '/v1/health')
await call(null, 'GET', '/v1/me', null, 401)
await call(A, 'GET', '/v1/me', null, 403)
await call(A, 'POST', '/v1/auth/register', { username: `ana_${run}`, display_name: 'Ana', birth_date: '2015-01-01' }, 400)
await call(A, 'POST', '/v1/auth/register', { username: 'a', display_name: 'Ana', birth_date: '1990-01-01' }, 400)
const prov = await call(A, 'GET', '/v1/provinces')
if (prov?.items?.length !== 52 || !prov.items.some((p) => p.id === 39 && p.name === 'Cantabria')) { failed++; console.log('✗ 52 provincias', prov?.items?.length) }
await call(A, 'GET', '/v1/tags')
await call(A, 'POST', '/v1/auth/register', { username: `ana_${run}`, display_name: 'Ana', birth_date: '1990-05-01' }, 400) // sin provincia
await call(A, 'POST', '/v1/auth/register', { username: `ana_${run}`, display_name: 'Ana', birth_date: '1990-05-01', province_id: 53 }, 400)
const a = await call(A, 'POST', '/v1/auth/register', { username: `ana_${run}`, display_name: 'Ana Ruiz', birth_date: '1990-05-01', province_id: 39 })
const b = await call(B, 'POST', '/v1/auth/register', { username: `bea_${run}`, display_name: 'Beatriz', birth_date: '1988-02-03', province_id: 39 })
const cc = await call(C, 'POST', '/v1/auth/register', { username: `carla_${run}`, display_name: 'Carla', birth_date: '1999-09-09', province_id: 39, is_private: true })
await call(B, 'POST', '/v1/auth/register', { username: `bea2_${run}`, display_name: 'B', birth_date: '1988-02-03', province_id: 39 }, 409)
await call(C, 'POST', '/v1/auth/register', { username: `ana_${run}`, display_name: 'X', birth_date: '1990-01-01', province_id: 39 }, 409)

// --- Perfil, ajustes, etiquetas ---
await call(A, 'PATCH', '/v1/me', { bio: 'Trail y curvas', location_name: 'Madrid' })
if (a.province?.name !== 'Cantabria') { failed++; console.log('✗ provincia en el perfil', a.province) }
const pm = await call(A, 'PATCH', '/v1/me', { province_id: 28 })
if (pm.province?.name !== 'Madrid') { failed++; console.log('✗ cambiar provincia', pm.province) }
await call(A, 'PATCH', '/v1/me', { province_id: null }, 400)
await call(A, 'GET', '/v1/me/notification-settings')
await call(A, 'PATCH', '/v1/me/notification-settings', { notify_likes: false })
await call(A, 'POST', '/v1/me/devices', { fcm_token: `tok_${run}_aaaaaaaaaaaaaaaaaaaa`, platform: 'android' })
const tags = await call(A, 'GET', '/v1/tags')
await call(A, 'PUT', '/v1/me/tags', { tag_ids: tags.items.slice(0, 6).map((t) => t.id) }, 400)
await call(A, 'PUT', '/v1/me/tags', { tag_ids: tags.items.slice(0, 3).map((t) => t.id) })
const avatar = await upload(A, 'avatar')
await call(A, 'PATCH', '/v1/me', { avatar_key: avatar })

// --- Búsqueda ---
const s1 = await call(B, 'POST', '/v1/users/search', { username: `ana_${run}` })
if (s1.items.length !== 1) { failed++; console.log('✗ búsqueda por username') }
const s2 = await call(B, 'POST', '/v1/users/search', { name: 'Ana', username: `nadie_${run}` })
if (s2.items.length !== 0) { failed++; console.log('✗ búsqueda name+username debe cumplir ambos') }
await call(B, 'POST', '/v1/users/search', {}, 400)

// --- Seguir ---
await call(B, 'POST', `/v1/users/${a.id}/follow`)
const fc = await call(B, 'POST', `/v1/users/${cc.id}/follow`)
if (fc.status !== 'pending') { failed++; console.log('✗ cuenta privada debe quedar pendiente') }
await call(B, 'GET', `/v1/users/${cc.id}/posts`, null, 403)
await call(C, 'GET', '/v1/me/follow-requests')
await call(C, 'POST', `/v1/me/follow-requests/${b.id}`, null, 204)
await call(B, 'GET', `/v1/users/${cc.id}/posts`)
await call(A, 'GET', `/v1/users/${a.id}/followers`)
const pa = await call(B, 'GET', `/v1/users/${a.id}`)
if (pa.followers_count !== 1 || pa.relationship.following !== 'accepted') { failed++; console.log('✗ contadores de seguir', pa) }
const ctB = await call(B, 'GET', '/v1/me/contacts')
if (!ctB.items.some((u) => u.id === a.id) || !ctB.items.some((u) => u.id === cc.id)) { failed++; console.log('✗ contactos de B', ctB) }
const ctA = await call(A, 'GET', `/v1/me/contacts?q=${encodeURIComponent(b.username)}`)
if (ctA.items.length !== 1 || ctA.items[0].id !== b.id) { failed++; console.log('✗ contactos de A filtrados', ctA) }

// --- Garaje ---
const moto = await call(A, 'POST', '/v1/me/motorcycles', { brand: 'Honda', model: 'Africa Twin', year: 2022, displacement_cc: 1084, is_main: true, odometer_km: 18000 })
if (moto.odometer_km !== 18000 || moto.total_km !== 0) { failed++; console.log('✗ km iniciales de la moto', moto.odometer_km, moto.total_km) }
await call(A, 'POST', '/v1/me/motorcycles', { brand: 'Yamaha', model: 'MT-07', is_main: true })
const motoKey = await upload(A, 'motorcycle_photo')
await call(A, 'POST', `/v1/me/motorcycles/${moto.id}/photos`, { key: motoKey })
await call(A, 'POST', `/v1/me/motorcycles/${moto.id}/photos`, { key: `u/${b.id}/motorcycle_photo/x.jpg` }, 400)
const garage = await call(B, 'GET', `/v1/users/${a.id}/motorcycles`)
if (garage.items.filter((m) => m.is_main).length !== 1) { failed++; console.log('✗ solo una moto principal') }

// --- Publicaciones ---
const p1 = await upload(A, 'post_photo')
const post = await call(A, 'POST', '/v1/posts', { body: 'Primera ruta', photos: [{ key: p1, width: 1080, height: 1350 }], motorcycle_id: moto.id })
await call(A, 'POST', '/v1/posts', { body: '   ', photos: [] }, 400)
{
  const soloTexto = await call(A, 'POST', '/v1/posts', { body: 'Solo con descripción' }, 201)
  if (soloTexto?.photos?.length === 0) passed++
  else { failed++; console.log('✗ publicación solo con texto', soloTexto) }
  await call(A, 'DELETE', `/v1/posts/${soloTexto.id}`, null, 204)
}
const feed = await call(B, 'GET', '/v1/feed')
if (!feed.items.some((x) => x.kind === 'post' && x.post?.id === post.id)) { failed++; console.log('✗ el feed de B debe tener el post de A') }
// Quien no sigue a nadie ve después las publicaciones de cuentas públicas (paginando de 1 en 1, sin repetir)
const D = `dani${run}`
const dd = await call(D, 'POST', '/v1/auth/register', { username: `dani_${run}`, display_name: 'Dani', birth_date: '1992-01-01', province_id: 28 })
{
  const seen = []
  let cursor = null
  for (let i = 0; i < 200; i++) {
    const pg = await call(D, 'GET', `/v1/feed?limit=1${cursor ? `&cursor=${cursor}` : ''}`)
    seen.push(...pg.items.filter((x) => x.kind === 'post').map((x) => x.post.id))
    cursor = pg.next_cursor
    if (!cursor) break
  }
  if (!seen.includes(post.id)) { failed++; console.log('✗ el feed de D (no sigue a nadie) debe tener el post público de A') }
  if (new Set(seen).size !== seen.length) { failed++; console.log('✗ el feed de D repite publicaciones al paginar') }
}
// B sigue a A y a C (cuenta privada): sus publicaciones salen antes que las de otros, aunque estas sean más nuevas
{
  const photo = async (u) => [{ key: await upload(u, 'post_photo'), width: 1080, height: 1350 }]
  const pc = await call(C, 'POST', '/v1/posts', { body: 'De cuenta privada', photos: await photo(C) })
  const pd = await call(D, 'POST', '/v1/posts', { body: 'De alguien a quien B no sigue', photos: await photo(D) })
  const ids = []
  let cursor = null
  for (let i = 0; i < 300; i++) {
    const pg = await call(B, 'GET', `/v1/feed?limit=3${cursor ? `&cursor=${cursor}` : ''}`)
    ids.push(...pg.items.filter((x) => x.kind === 'post').map((x) => x.post.id))
    cursor = pg.next_cursor
    if (!cursor || ids.includes(pd.id)) break
  }
  const iA = ids.indexOf(post.id), iC = ids.indexOf(pc.id), iD = ids.indexOf(pd.id)
  if (iA < 0 || iC < 0 || iD < 0 || iD < iA || iD < iC) { failed++; console.log('✗ feed: primero las de quien sigo, luego las demás', { iA, iC, iD }) }
  if (new Set(ids).size !== ids.length) { failed++; console.log('✗ el feed de B repite publicaciones al paginar') }
  // Enlaces para compartir: solo contenido público, sin sesión
  const page = async (path, status, mustHave) => {
    const res = await fetch(BASE + path)
    const html = await res.text()
    if (res.status === status && (!mustHave || html.includes(mustHave))) passed++
    else { failed++; console.log(`✗ página ${path} → ${res.status} (esperado ${status}${mustHave ? ` con «${mustHave}»` : ''})`) }
    return html
  }
  const shared = await page(`/p/${post.id}`, 200, 'Primera ruta')
  if (!shared.includes('og:title') || !shared.includes('play.google.com')) { failed++; console.log('✗ página de compartir sin vista previa o sin Google Play') }
  await page(`/p/${pc.id}`, 404, 'no está disponible') // cuenta privada
  await page('/p/no-existe', 404)
  await page('/r/0190a4c2-0000-7000-8000-000000000000', 404)
  await page('/m/0190a4c2-0000-7000-8000-000000000000', 404)
  {
    const res = await fetch(BASE + '/.well-known/assetlinks.json')
    const al = await res.json()
    if (res.ok && al[0]?.target?.package_name === 'com.rodada.rodada' && al[0].target.sha256_cert_fingerprints.length > 0) passed++
    else { failed++; console.log('✗ assetlinks.json', al) }
  }
  await call(C, 'DELETE', `/v1/posts/${pc.id}`, null, 204)
  await call(D, 'DELETE', `/v1/posts/${pd.id}`, null, 204)
}
await call(B, 'POST', `/v1/posts/${post.id}/like`)
await call(B, 'POST', `/v1/posts/${post.id}/like`)
const cm = await call(B, 'POST', `/v1/posts/${post.id}/comments`, { body: '¡Qué pasada!' })
const comments = await call(A, 'GET', `/v1/posts/${post.id}/comments`)
const pv = await call(A, 'GET', `/v1/posts/${post.id}`)
if (pv.like_count !== 1 || pv.comment_count !== 1) { failed++; console.log('✗ contadores del post', pv) }
await call(A, 'PATCH', `/v1/posts/${post.id}`, { body: 'Primera ruta editada' })
await call(A, 'DELETE', `/v1/comments/${cm.id}`, null, 204)
await call(B, 'PATCH', `/v1/posts/${post.id}`, { body: 'hack' }, 404)

// --- Rutas ---
// Guardar una ruta privada no es compartirla: no da «Primera ruta compartida».
const achCodes = async () => (await call(A, 'GET', `/v1/users/${a.id}/achievements`)).items.map((x) => x.code)
const priv = await call(A, 'POST', '/v1/routes', {
  title: 'Solo para mí', origin: { lat: 40.41, lng: -3.70 }, destination: { lat: 40.5, lng: -3.8 }, visibility: 'private',
})
if ((await achCodes()).includes('first_shared_route')) { failed++; console.log('✗ logro de ruta compartida con una ruta privada') }
const route = await call(A, 'POST', '/v1/routes', {
  title: 'Puertos de la Sierra', origin: { name: 'Madrid', lat: 40.41, lng: -3.70 }, destination: { name: 'Segovia', lat: 40.94, lng: -4.11 },
  waypoints: [{ name: 'Navacerrada', lat: 40.79, lng: -4.0 }], distance_m: 95000, visibility: 'followers', tags: ['curves', 'mountain_pass', 'curves'],
})
if (JSON.stringify(route.tags) !== '["curves","mountain_pass"]') { failed++; console.log('✗ etiquetas de ruta al crear', route.tags) }
await call(A, 'POST', '/v1/routes', { title: 'X', origin: { lat: 40, lng: -3 }, destination: { lat: 40.1, lng: -3.1 }, tags: ['beach'] }, 400)
const links = await call(B, 'GET', `/v1/routes/${route.id}/maps-links`)
if (!links.google_maps?.includes('waypoints')) { failed++; console.log('✗ enlace Google Maps', links) }
await call(C, 'GET', `/v1/routes/${route.id}`, null, 404)
await call(B, 'GET', `/v1/users/${a.id}/routes`)
if (!(await achCodes()).includes('first_shared_route')) { failed++; console.log('✗ logro de ruta compartida al compartir una ruta') }
await call(A, 'DELETE', `/v1/routes/${priv.id}`, null, [200, 204])
// Valoración con motos (1 a 5)
const own = await call(A, 'PUT', `/v1/routes/${route.id}/rating`, { rating: 5 }) // el autor puede valorar su ruta (0013)
if (own.count !== 1 || own.mine !== 5) { failed++; console.log('✗ valorar ruta propia', own) }
await call(A, 'DELETE', `/v1/routes/${route.id}/rating`)
await call(B, 'PUT', `/v1/routes/${route.id}/rating`, { rating: 6 }, 400)
await call(C, 'PUT', `/v1/routes/${route.id}/rating`, { rating: 4 }, 404) // no puede verla
const r1 = await call(B, 'PUT', `/v1/routes/${route.id}/rating`, { rating: 5 })
const r2 = await call(B, 'PUT', `/v1/routes/${route.id}/rating`, { rating: 3 })
if (r1.average !== 5 || r2.average !== 3 || r2.count !== 1 || r2.mine !== 3) { failed++; console.log('✗ valoración', r1, r2) }
const rv = await call(B, 'GET', `/v1/routes/${route.id}`)
if (rv.rating?.mine !== 3 || rv.rating?.count !== 1) { failed++; console.log('✗ valoración en la ruta', rv.rating) }
const r3 = await call(B, 'DELETE', `/v1/routes/${route.id}/rating`)
if (r3.count !== 0 || r3.average !== null) { failed++; console.log('✗ quitar valoración', r3) }
await call(B, 'PUT', `/v1/routes/${route.id}/rating`, { rating: 4 })
// Descubrir: buscador de rutas
const rs1 = await call(B, 'POST', '/v1/routes/search', { text: 'navacerrada' })
if (!rs1.items.some((x) => x.id === route.id)) { failed++; console.log('✗ buscar ruta por lugar de paso') }
const rsMine = await call(A, 'POST', '/v1/routes/search', { text: 'navacerrada' })
if (rsMine.items.some((x) => x.id === route.id)) { failed++; console.log('✗ mi ruta «solo seguidores» no sale en mi Descubrir') }
const ownPub = await call(A, 'POST', '/v1/routes', { title: `Costa ${run}`, origin: { lat: 43.4, lng: -3.8 }, destination: { lat: 43.45, lng: -3.9 }, visibility: 'public' })
const rsOwn = await call(A, 'POST', '/v1/routes/search', { text: `Costa ${run}` })
if (!rsOwn.items.some((x) => x.id === ownPub.id)) { failed++; console.log('✗ mis rutas públicas salen en Descubrir') }
{
  const res = await fetch(`${BASE}/r/${ownPub.id}`)
  if (res.status === 200 && (await res.text()).includes(`Costa ${run}`)) passed++
  else { failed++; console.log('✗ página de compartir de una ruta pública', res.status) }
}
await call(A, 'DELETE', `/v1/routes/${ownPub.id}`, null, 204)
const rs2 = await call(C, 'POST', '/v1/routes/search', { text: 'Sierra' })
if (rs2.items.some((x) => x.id === route.id)) { failed++; console.log('✗ C no sigue a A: no debe ver la ruta de seguidores') }
const rs3 = await call(B, 'POST', '/v1/routes/search', { lat: 40.45, lng: -3.72, radius_km: 30, sort: 'distance' })
const hit = rs3.items.find((x) => x.id === route.id)
if (!hit || !(hit.distance_from_me_km < 10)) { failed++; console.log('✗ buscar rutas cerca del móvil', hit?.distance_from_me_km) }
const rs4 = await call(B, 'POST', '/v1/routes/search', { lat: 43.3, lng: -2.0, radius_km: 30 })
if (rs4.items.some((x) => x.id === route.id)) { failed++; console.log('✗ ruta fuera del radio') }
await call(B, 'POST', '/v1/routes/search', { sort: 'distance' }, 400)
const rs5 = await call(B, 'POST', '/v1/routes/search', { sort: 'rating', min_km: 90, max_km: 100 })
if (!rs5.items.some((x) => x.id === route.id)) { failed++; console.log('✗ filtro por km') }
const rt1 = await call(B, 'POST', '/v1/routes/search', { tags: ['curves', 'mountain_pass'] })
if (!rt1.items.some((x) => x.id === route.id)) { failed++; console.log('✗ filtro por etiquetas Curvas + Puertos') }
const rt2 = await call(B, 'POST', '/v1/routes/search', { tags: ['offroad'] })
if (rt2.items.some((x) => x.id === route.id)) { failed++; console.log('✗ filtro Off-road no debe sacar la ruta') }
const rp = await call(A, 'PATCH', `/v1/routes/${route.id}`, { tags: ['offroad'] })
if (JSON.stringify(rp.tags) !== '["offroad"]') { failed++; console.log('✗ cambiar etiquetas de ruta', rp.tags) }
await call(A, 'PATCH', `/v1/routes/${route.id}`, { tags: ['curves', 'mountain_pass'] })
const mine = await call(A, 'POST', '/v1/routes/search', { text: 'Sierra' })
if (mine.items.some((x) => x.id === route.id)) { failed++; console.log('✗ no salen mis propias rutas en Descubrir') }

// --- Quedadas ---
const meetup = await call(A, 'POST', '/v1/meetups', {
  title: 'Ruta de los pantanos', starts_at: inFuture, meeting_point_name: 'Plaza de la Estación', meeting_point_city: 'Collado Villalba', meeting_point_province: 'Madrid', meeting_point_lat: 40.63, meeting_point_lng: -4.0,
  route_id: route.id, max_attendees: 2,
})
if (meetup.meeting_point?.city !== 'Collado Villalba' || meetup.meeting_point?.province !== 'Madrid') { failed++; console.log('✗ municipio de la quedada', meetup.meeting_point) }
// Páginas de compartir de rutas y quedadas
for (const [path, status, text] of [[`/r/${route.id}`, 404, 'no está disponible'], [`/m/${meetup.id}`, 200, 'Ruta de los pantanos']]) {
  const res = await fetch(BASE + path)
  const html = await res.text()
  if (res.status === status && html.includes(text)) passed++
  else { failed++; console.log(`✗ página ${path} → ${res.status} (esperado ${status} con «${text}»)`) }
}
await call(A, 'POST', '/v1/meetups', { title: 'Sin municipio', starts_at: inFuture, meeting_point_name: 'X', meeting_point_lat: 40.6, meeting_point_lng: -4.0 }, 400)
const mc = await call(B, 'POST', '/v1/meetups/search', { city: 'villalba' })
if (!mc.items.some((m) => m.id === meetup.id)) { failed++; console.log('✗ búsqueda de quedadas por municipio') }
const mc2 = await call(B, 'POST', '/v1/meetups/search', { city: 'Chinchón' })
if (mc2.items.some((m) => m.id === meetup.id)) { failed++; console.log('✗ municipio que no coincide') }
const ms = await call(B, 'POST', '/v1/meetups/search', { lat: 40.6, lng: -4.0, radius_km: 20 })
if (!ms.items.some((m) => m.id === meetup.id)) { failed++; console.log('✗ búsqueda de quedadas por zona') }
const ms2 = await call(B, 'POST', '/v1/meetups/search', { lat: 43.3, lng: -2.0, radius_km: 20 })
if (ms2.items.some((m) => m.id === meetup.id)) { failed++; console.log('✗ quedada fuera del radio') }
// Ordenadas por distancia a la ubicación actual del móvil
const meetupFar = await call(A, 'POST', '/v1/meetups', {
  title: 'Más lejos', starts_at: inFuture - 3600, meeting_point_name: 'Plaza', meeting_point_city: 'El Espinar', meeting_point_lat: 40.72, meeting_point_lng: -4.15,
})
const md = await call(B, 'POST', '/v1/meetups/search', { lat: 40.62, lng: -4.0, radius_km: 50, sort: 'distance' })
const iNear = md.items.findIndex((m) => m.id === meetup.id), iFar = md.items.findIndex((m) => m.id === meetupFar.id)
if (iNear < 0 || iFar < 0 || iNear > iFar || !(md.items[iNear].distance_km < md.items[iFar].distance_km)) { failed++; console.log('✗ quedadas por distancia', iNear, iFar) }
await call(B, 'POST', '/v1/meetups/search', { sort: 'distance' }, 400)
// Inicio con quedadas públicas a ~50 km
const fn = await call(B, 'GET', '/v1/feed?lat=40.62&lng=-4.01')
if (!fn.items.some((x) => x.kind === 'meetup' && x.meetup.id === meetup.id)) { failed++; console.log('✗ quedada cercana en el inicio') }
const fFar = await call(B, 'GET', '/v1/feed?lat=43.3&lng=-2.0')
if (fFar.items.some((x) => x.kind === 'meetup')) { failed++; console.log('✗ quedada lejana no debe salir en el inicio') }
const fNo = await call(B, 'GET', '/v1/feed')
if (fNo.items.some((x) => x.kind === 'meetup')) { failed++; console.log('✗ sin ubicación no hay quedadas') }
// Las rutas publicadas no salen en el inicio, pero sí en el perfil
const routePost = await call(A, 'POST', '/v1/posts', { body: 'Mi ruta', photos: [], route_id: route.id }, 201)
const fRoute = await call(B, 'GET', '/v1/feed?limit=50')
if (fRoute.items.some((x) => x.kind === 'post' && x.post?.id === routePost.id)) { failed++; console.log('✗ la ruta publicada no debe salir en el inicio') }
const aPosts = await call(B, 'GET', `/v1/users/${a.id}/posts?limit=50`)
if (!aPosts.items.some((p) => p.id === routePost.id)) { failed++; console.log('✗ la ruta publicada debe salir en el perfil') }
const fnC = await call(C, 'GET', '/v1/feed?lat=40.62&lng=-4.01')
if (!fnC.items.some((x) => x.kind === 'meetup' && x.meetup.id === meetup.id)) { failed++; console.log('✗ quedada pública de cualquiera en el inicio de C') }
await call(B, 'GET', '/v1/feed?lat=40.62', null, 400)
await call(A, 'DELETE', `/v1/meetups/${meetupFar.id}`, null, 204)
await call(B, 'PUT', `/v1/meetups/${meetup.id}/attendance`, { response: 'going' })
await call(C, 'PUT', `/v1/meetups/${meetup.id}/attendance`, { response: 'going' }, 409)
const att = await call(B, 'GET', `/v1/meetups/${meetup.id}/attendees`)
const attA = att.items.find((x) => x.user.id === a.id)
if (attA?.main_motorcycle?.model !== 'MT-07') { failed++; console.log('✗ moto principal en apuntados', attA) }
await call(B, 'POST', `/v1/meetups/${meetup.id}/comments`, { body: 'Llevo bocadillos' })
// Mis quedadas: B va a la de A; C no va a ninguna
const myB = await call(B, 'GET', '/v1/me/meetups')
if (!myB.items.some((m) => m.id === meetup.id && m.my_response === 'going')) { failed++; console.log('✗ /v1/me/meetups de B debe tener la quedada', myB) }
const myA = await call(A, 'GET', '/v1/me/meetups?when=upcoming&limit=1')
if (myA.items.length !== 1) { failed++; console.log('✗ /v1/me/meetups de A (organizador)', myA) }
const pastB = await call(B, 'GET', '/v1/me/meetups?when=past')
if (pastB.items.length !== 0) { failed++; console.log('✗ B no tiene quedadas pasadas', pastB) }
const myC = await call(C, 'GET', '/v1/me/meetups')
if (myC.items.length !== 0) { failed++; console.log('✗ C no va a ninguna quedada', myC) }
await call(B, 'GET', '/v1/me/meetups?when=ayer', null, 400)
await call(A, 'PATCH', `/v1/meetups/${meetup.id}`, { title: 'Ruta de los pantanos (cambio de hora)' })

// --- Notificaciones ---
const notifs = await call(A, 'GET', '/v1/me/notifications')
if (notifs.items.length < 2) { failed++; console.log('✗ notificaciones de A', notifs.items.length) }
await call(A, 'GET', '/v1/me/notifications/unread-count')
await call(A, 'POST', '/v1/me/notifications/read', {})
// Borrar una: solo la mía, y desaparece de la lista
const gone = notifs.items[0].id
await call(B, 'DELETE', `/v1/me/notifications/${gone}`, null, 404)
await call(A, 'DELETE', `/v1/me/notifications/${gone}`, null, 204)
await call(A, 'DELETE', `/v1/me/notifications/${gone}`, null, 404)
if ((await call(A, 'GET', '/v1/me/notifications')).items.some((n) => n.id === gone)) { failed++; console.log('✗ notificación borrada sigue en la lista') }

// --- Entrega 2: grabador, logros, historias, mensajes ---
const track = await upload(A, 'track', 'application/json')
const ride = await call(A, 'POST', '/v1/rides', {
  motorcycle_id: moto.id, distance_m: 320000, duration_s: 18000, started_at: inFuture - 8 * 86400, ended_at: inFuture - 8 * 86400 + 18000, track_key: track,
})
if (!ride.new_achievements.includes('long_ride_300')) { failed++; console.log('✗ logro ruta de 300 km', ride.new_achievements) }
await call(A, 'GET', '/v1/me/rides')
const garageA = await call(A, 'GET', `/v1/users/${a.id}/motorcycles`)
const africa = garageA.items.find((m) => m.id === moto.id)
if (africa.odometer_km !== 18320 || africa.total_km !== 320) { failed++; console.log('✗ km moto tras grabar 320', africa.odometer_km, africa.total_km) }
const edited = await call(A, 'PATCH', `/v1/me/motorcycles/${moto.id}`, { odometer_km: 20000 })
if (edited.odometer_km !== 20000 || edited.total_km !== 320) { failed++; console.log('✗ editar km de la moto', edited.odometer_km, edited.total_km) }
const meStats = await call(A, 'GET', `/v1/users/${a.id}/stats`)
if (meStats.total_km !== 320) { failed++; console.log('✗ km a mano no cuentan para el perfil', meStats.total_km) }
// Moto de la ruta: sin motorcycle_id usa la Principal; se puede cambiar después
const track2 = await upload(A, 'track', 'application/json')
const ride2 = await call(A, 'POST', '/v1/rides', { distance_m: 10000, duration_s: 900, started_at: inFuture - 7 * 86400, ended_at: inFuture - 7 * 86400 + 900, track_key: track2 })
if (ride2.ride.motorcycle?.model !== 'MT-07') { failed++; console.log('✗ moto Principal por defecto', ride2.ride.motorcycle) }
const moved = await call(A, 'PATCH', `/v1/rides/${ride2.ride.id}`, { motorcycle_id: moto.id })
if (moved.motorcycle?.model !== 'Africa Twin') { failed++; console.log('✗ cambiar moto de la ruta', moved.motorcycle) }
await call(B, 'PATCH', `/v1/rides/${ride2.ride.id}`, { motorcycle_id: null }, 404)
await call(A, 'PATCH', `/v1/rides/${ride2.ride.id}`, { motorcycle_id: '0190a4c2-0000-7000-8000-000000000000' }, 400)
await call(A, 'DELETE', `/v1/rides/${ride2.ride.id}`, undefined, 204)
// Viaje de varios días con paradas
const trip = await call(A, 'POST', '/v1/trips', { title: 'Picos de Europa' }, 201)
await call(A, 'POST', '/v1/trips', { title: 'Otro' }, 409)
const t0 = inFuture - 6 * 86400
const tk1 = await upload(A, 'track', 'application/json')
const st1 = await call(A, 'POST', '/v1/rides', {
  distance_m: 180000, duration_s: 14400, started_at: t0, ended_at: t0 + 14400, track_key: tk1, trip_id: trip.id,
  stops: [{ kind: 'food', lat: 43.2, lng: -4.6, started_at: t0 + 3600, ended_at: t0 + 4800 }, { kind: 'fuel', lat: 43.1, lng: -4.7, started_at: t0 + 7200 }],
})
if (st1.ride.day_number !== 1 || st1.ride.stops.length !== 2 || st1.ride.stops[0].kind !== 'food') { failed++; console.log('✗ etapa 1 con paradas', st1.ride) }
const tk2 = await upload(A, 'track', 'application/json')
await call(A, 'POST', '/v1/rides', { distance_m: 1000, duration_s: 60, started_at: t0, ended_at: t0 + 60, track_key: tk2, stops: [{ kind: 'photo', lat: 1, lng: 1, started_at: t0 - 9999 }] }, 400)
await call(B, 'POST', '/v1/rides', { distance_m: 1000, duration_s: 60, started_at: t0, ended_at: t0 + 60, track_key: await upload(B, 'track', 'application/json'), trip_id: trip.id }, 400)
const st2 = await call(A, 'POST', '/v1/rides', { distance_m: 150000, duration_s: 12000, started_at: t0 + 86400, ended_at: t0 + 86400 + 12000, track_key: tk2, trip_id: trip.id })
if (st2.ride.day_number !== 2) { failed++; console.log('✗ etapa 2', st2.ride.day_number) }
const tv = await call(A, 'GET', `/v1/trips/${trip.id}`)
if (tv.days !== 2 || tv.distance_km !== 330 || tv.stages[0].stops !== 2) { failed++; console.log('✗ resumen del viaje', tv) }
await call(B, 'GET', `/v1/trips/${trip.id}`, null, 404)
const closed = await call(A, 'PATCH', `/v1/trips/${trip.id}`, { status: 'closed' })
if (!closed.new_achievements.includes('multi_day_trip')) { failed++; console.log('✗ logro viaje de varios días', closed.new_achievements) }
const tk3 = await upload(A, 'track', 'application/json')
await call(A, 'POST', '/v1/rides', { distance_m: 1000, duration_s: 60, started_at: t0, ended_at: t0 + 60, track_key: tk3, trip_id: trip.id }, 409)
await call(A, 'GET', '/v1/me/trips')
// Publicar el viaje entero: suma todas las etapas y las marca todas
const tripTrack = await upload(A, 'track', 'application/json')
const tripPub = await call(A, 'POST', `/v1/rides/${st2.ride.id}/publish`, { title: 'Picos entero', origin: { lat: 43.2, lng: -4.6 }, destination: { lat: 43.1, lng: -4.7 }, track_key: tripTrack, visibility: 'private' }, 201)
if (tripPub.distance_km !== 330 || tripPub.duration_min !== 440) { failed++; console.log('✗ ruta del viaje entero', tripPub.distance_km, tripPub.duration_min) }
const st1Pub = await call(A, 'GET', `/v1/rides/${st1.ride.id}`)
if (st1Pub.route_id !== tripPub.id) { failed++; console.log('✗ todas las etapas publicadas', st1Pub.route_id) }
await call(A, 'POST', `/v1/rides/${st1.ride.id}/publish`, { title: 'Otra vez', origin: { lat: 43.2, lng: -4.6 }, destination: { lat: 43.1, lng: -4.7 }, track_key: await upload(A, 'track', 'application/json') }, 409)
await call(A, 'DELETE', `/v1/routes/${tripPub.id}`, null, 204)
await call(A, 'DELETE', `/v1/trips/${trip.id}`, null, 204)
await call(A, 'DELETE', `/v1/rides/${st1.ride.id}`, null, 204)
await call(A, 'DELETE', `/v1/rides/${st2.ride.id}`, null, 204)
const pub = await call(A, 'POST', `/v1/rides/${ride.ride.id}/publish`, { title: 'Grabada', origin: { lat: 40, lng: -3 }, destination: { lat: 41, lng: -4 }, tags: ['curves'], rating: 4, visibility: 'private' }, 201)
if (pub.rating?.mine !== 4 || pub.rating?.count !== 1 || pub.tags?.[0] !== 'curves') { failed++; console.log('✗ valorar y etiquetar al terminar la grabación', pub.rating, pub.tags) }
const stats = await call(B, 'GET', `/v1/users/${a.id}/stats`)
if (stats.total_km !== 320) { failed++; console.log('✗ km totales', stats) }
const achA = await call(B, 'GET', `/v1/users/${a.id}/achievements`)
const allAch = await call(A, 'GET', '/v1/achievements')
if (allAch.items.length !== 21) { failed++; console.log('✗ 21 logros en total', allAch.items.length) }
if (allAch.items[2]?.code !== 'km_5000') { failed++; console.log('✗ orden de logros', allAch.items.slice(0, 4).map((x) => x.code)) }
if (achA.items.some((x) => x.code === 'first_meetup_organized')) { failed++; console.log('✗ el logro Organizador solo se da al cerrar una quedada iniciada') }
if (achA.items.some((x) => x.code === 'km_1000')) { failed++; console.log('✗ km_1000 no debería estar con 320 km') }

const storyKey = await upload(A, 'story', 'video/mp4')
await call(A, 'POST', '/v1/stories', { media_type: 'video', media_key: storyKey }, 400)
const story = await call(A, 'POST', '/v1/stories', { media_type: 'video', media_key: storyKey, duration_s: 12 })
const overlayKey = await upload(A, 'story', 'image/png')
const story2 = await call(A, 'POST', '/v1/stories', { media_type: 'video', media_key: (await upload(A, 'story', 'video/mp4')), duration_s: 5, overlay_key: overlayKey, filter: 'atardecer' })
if (!story2.overlay_url || story2.filter !== 'atardecer') { failed++; console.log('✗ historia con capa y filtro', story2.overlay_url, story2.filter) }
await call(A, 'POST', '/v1/stories', { media_type: 'video', media_key: storyKey, duration_s: 5, overlay_key: storyKey }, 400)
await call(A, 'POST', '/v1/stories', { media_type: 'video', media_key: storyKey, duration_s: 5, filter: 'psicodelico' }, 400)
await call(A, 'DELETE', `/v1/stories/${story2.id}`, null, 204)
const sf = await call(B, 'GET', '/v1/stories/feed')
if (!sf.items.some((g) => g.user.id === a.id)) { failed++; console.log('✗ historias en el feed de B') }
await call(B, 'POST', `/v1/stories/${story.id}/view`, null, 204)
const viewers = await call(A, 'GET', `/v1/stories/${story.id}/viewers`)
if (viewers.items.length !== 1) { failed++; console.log('✗ vistas de la historia') }
await call(B, 'GET', `/v1/stories/${story.id}/viewers`, null, 404)

const conv = await call(B, 'POST', '/v1/conversations', { user_id: a.id })
await call(B, 'POST', `/v1/conversations/${conv.id}/messages`, { body: 'Hola Ana, ¿vienes el sábado?' }, 201)
const convA = await call(A, 'GET', '/v1/conversations')
if (!convA.items[0]?.unread) { failed++; console.log('✗ chat no leído para A') }
await call(A, 'GET', `/v1/conversations/${conv.id}/messages`)
await call(A, 'POST', `/v1/conversations/${conv.id}/read`, null, 204)
await call(C, 'GET', `/v1/conversations/${conv.id}/messages`, null, 404)

// --- Entrega 3: clubes ---
const club = await call(A, 'POST', '/v1/clubs', { name: `Moteros ${run}`, description: 'Club de la sierra', is_private: true })
await call(B, 'POST', '/v1/clubs', { name: `moteros ${run}` }, 409)
const cs = await call(B, 'POST', '/v1/clubs/search', { name: `oteros ${run}` })
if (cs.items.length !== 1) { failed++; console.log('✗ búsqueda de clubes') }
const join = await call(B, 'POST', `/v1/clubs/${club.id}/membership`)
if (join.status !== 'pending') { failed++; console.log('✗ club privado: solicitud pendiente') }
await call(B, 'GET', `/v1/clubs/${club.id}/posts`, null, 403)
await call(A, 'PATCH', `/v1/clubs/${club.id}/members/${b.id}`, { status: 'active' })
const cp = await upload(B, 'post_photo')
await call(B, 'POST', '/v1/posts', { body: 'Foto del club', photos: [{ key: cp }], club_id: club.id }, 201)
await call(B, 'GET', `/v1/clubs/${club.id}/posts`)
// Chat del club (migración 0007)
const cm1 = await call(B, 'POST', `/v1/clubs/${club.id}/chat/messages`, { body: '¿Quién sube el sábado?' })
await call(C, 'GET', `/v1/clubs/${club.id}/chat/messages`, null, 403)
await call(C, 'POST', `/v1/clubs/${club.id}/chat/messages`, { body: 'hola' }, 403)
const chat = await call(A, 'GET', `/v1/clubs/${club.id}/chat/messages`)
if (chat.items?.[0]?.body !== '¿Quién sube el sábado?' || !chat.items[0].sender?.username) { failed++; console.log('✗ chat del club', chat) }
const cA = await call(A, 'GET', `/v1/clubs/${club.id}`)
if (cA.chat_unread !== 1) { failed++; console.log('✗ no leídos del chat', cA.chat_unread) }
await call(A, 'POST', `/v1/clubs/${club.id}/chat/read`, null, 204)
const cA2 = await call(A, 'GET', `/v1/clubs/${club.id}`)
if (cA2.chat_unread !== 0) { failed++; console.log('✗ chat leído', cA2.chat_unread) }
await call(A, 'PATCH', `/v1/clubs/${club.id}/chat/settings`, { muted: true })
await call(A, 'DELETE', `/v1/clubs/${club.id}/chat/messages/${cm1.id}`, null, 204) // el presidente modera
// Un solo club por usuario (migración 0006)
const club2 = await call(C, 'POST', '/v1/clubs', { name: `Trail ${run}`, is_private: false })
await call(B, 'POST', '/v1/clubs', { name: `Otro ${run}` }, 409)
await call(B, 'POST', `/v1/clubs/${club2.id}/membership`, null, 409)
await call(A, 'POST', `/v1/clubs/${club2.id}/membership`, null, 409)
await call(A, 'POST', '/v1/meetups', {
  title: 'Salida del club', starts_at: inFuture, meeting_point_name: 'Sede', meeting_point_city: 'Aranjuez', meeting_point_lat: 40.5, meeting_point_lng: -3.9, club_id: club.id,
}, 201)
await call(B, 'GET', `/v1/clubs/${club.id}/meetups`)
await call(A, 'PATCH', `/v1/clubs/${club.id}/members/${b.id}`, { role: 'president' })
await call(A, 'DELETE', `/v1/clubs/${club.id}/membership`, null, 204)
await call(A, 'POST', `/v1/clubs/${club2.id}/membership`) // ya sin club, puede unirse
await call(B, 'GET', `/v1/clubs/${club.id}/members`)
await call(B, 'GET', '/v1/me/clubs')
await call(A, 'POST', '/v1/routes/generate', { mode: 'round_trip', origin: { lat: 40.4, lng: -3.7 }, round_trip_km: 100 }, [200, 503])

// --- Denuncias y bloqueos ---
await call(C, 'POST', '/v1/reports', { target_type: 'post', target_id: post.id, reason: 'spam' }, 201)
await call(C, 'POST', '/v1/reports', { target_type: 'post', target_id: post.id, reason: 'spam' }, 409)
await call(C, 'POST', `/v1/users/${a.id}/block`, null, 204)
await call(A, 'GET', `/v1/users/${cc.id}`, null, 404)
await call(C, 'DELETE', `/v1/users/${a.id}/block`, null, 204)

// --- Administración ---
await call(A, 'GET', '/v1/admin/reports', null, 403)
if (process.env.ADMIN_UID) {
  const ADM = process.env.ADMIN_UID
  const reps = await call(ADM, 'GET', '/v1/admin/reports')
  const rep = reps.items.find((r) => r.target_id === post.id)
  await call(ADM, 'POST', `/v1/admin/reports/${rep.id}/resolve`, { action: 'remove' })
  await call(B, 'GET', `/v1/posts/${post.id}`, null, 404)
  const ban1 = await call(ADM, 'POST', `/v1/admin/users/${cc.id}/ban`, { reason: 'Spam' })
  if (ban1.ban_number !== 1) { failed++; console.log('✗ primer baneo', ban1) }
  await call(C, 'GET', '/v1/me', null, 403)
  await call(ADM, 'DELETE', `/v1/admin/users/${cc.id}/ban`)
  await call(C, 'GET', '/v1/me')
  await call(ADM, 'POST', `/v1/admin/users/${cc.id}/ban`, { reason: '1' })
  await call(ADM, 'POST', `/v1/admin/users/${cc.id}/ban`, { reason: '2' })
  const ban3 = await call(ADM, 'POST', `/v1/admin/users/${cc.id}/ban`, { reason: '3' })
  if (ban3.result !== 'account_deleted') { failed++; console.log('✗ tercer baneo', ban3) }
  await call(C, 'POST', '/v1/auth/register', { username: `carla2_${run}`, display_name: 'C', birth_date: '1999-09-09', province_id: 39 }, 403)
  await call(ADM, 'GET', `/v1/admin/users/${a.id}`)
}

// --- Ubicación en directo de una quedada (WebSocket + Durable Object) ---
{
  const { default: WS } = await import('ws')
  const today = await call(A, 'POST', '/v1/meetups', {
    title: 'Salida de hoy', starts_at: Math.floor(Date.now() / 1000) + 600,
    meeting_point_name: 'Gasolinera', meeting_point_city: 'Collado Villalba', meeting_point_province: 'Madrid', meeting_point_lat: 40.63, meeting_point_lng: -4.01,
  })
  await call(B, 'PUT', `/v1/meetups/${today.id}/attendance`, { response: 'going' })
  const here = { lat: 40.6315, lng: -4.0105, accuracy_m: 12 } // a ~80 m de la salida
  const far = { lat: 40.66, lng: -4.01, accuracy_m: 12 } // a ~3 km
  const livePath = (id) => `/v1/meetups/${id}/live`
  // Hasta que el organizador no la inicia, no hay directo
  if (today.live_state !== 'not_started') { failed++; console.log('✗ quedada sin iniciar', today.live_state) }
  await call(B, 'GET', livePath(today.id), null, 403)
  await call(B, 'POST', `/v1/meetups/${today.id}/start`, here, 403) // solo el organizador
  await call(A, 'POST', `/v1/meetups/${meetup.id}/start`, here, 400) // dentro de 7 días: demasiado pronto
  await call(A, 'POST', `/v1/meetups/${today.id}/finish`, null, 400) // no está en curso
  await call(A, 'POST', `/v1/meetups/${today.id}/start`, null, 400) // sin GPS
  await call(A, 'POST', `/v1/meetups/${today.id}/start`, far, 400) // lejos de la salida
  await call(A, 'POST', `/v1/meetups/${today.id}/start`, { ...here, accuracy_m: 900 }, 400) // GPS poco preciso
  await call(B, 'POST', `/v1/meetups/${today.id}/checkin`, here, 400) // aún sin iniciar
  const started = await call(A, 'POST', `/v1/meetups/${today.id}/start`, here)
  if (started?.live_state !== 'in_progress' || !started.started_at || !started.checked_in || started.checked_in_count !== 1) { failed++; console.log('✗ iniciar quedada', started) }
  // Sin duración ni ruta: hora + 4 h + 2 h
  if (started?.closes_at !== today.starts_at + 6 * 3600) { failed++; console.log('✗ cierre automático', started?.closes_at, today.starts_at) }
  await call(A, 'PATCH', `/v1/meetups/${today.id}`, { meeting_point_lat: 40.7 }, 400) // iniciada: no se cambia el lugar
  await call(A, 'PATCH', `/v1/meetups/${today.id}`, { duration_min: 120 })
  const moved = await call(A, 'GET', `/v1/meetups/${today.id}`)
  if (moved.closes_at !== today.starts_at + 4 * 3600) { failed++; console.log('✗ cambiar la duración mueve el cierre', moved.closes_at) }
  // Otra quedada del mismo organizador: no dos a la vez, ni en otro sitio enseguida
  const other = await call(A, 'POST', '/v1/meetups', {
    title: 'Otra salida', starts_at: Math.floor(Date.now() / 1000) + 900,
    meeting_point_name: 'Plaza', meeting_point_city: 'Segovia', meeting_point_lat: 40.95, meeting_point_lng: -4.12,
  })
  const atOther = { lat: 40.9502, lng: -4.1201, accuracy_m: 10 }
  await call(A, 'POST', `/v1/meetups/${other.id}/start`, atOther, 409) // ya tiene otra iniciada
  // Check-in de los apuntados
  await call(B, 'POST', `/v1/meetups/${today.id}/checkin`, far, 400)
  await call(D, 'POST', `/v1/meetups/${today.id}/checkin`, here, [403, 404]) // no apuntado
  await call(D, 'PUT', `/v1/meetups/${today.id}/attendance`, { response: 'maybe' })
  const ck = await call(B, 'POST', `/v1/meetups/${today.id}/checkin`, here)
  if (!ck.checked_in || ck.checked_in_count !== 2) { failed++; console.log('✗ check-in', ck) }
  await call(D, 'POST', `/v1/meetups/${today.id}/checkin`, here)
  // D graba una ruta corta durante la quedada (1 km; sin ruta en la quedada hacen falta 10 km): no cuenta
  {
    const t = Math.floor(Date.now() / 1000)
    await call(D, 'POST', '/v1/rides', { distance_m: 1000, duration_s: 120, started_at: t - 120, ended_at: t, track_key: await upload(D, 'track', 'application/json') })
  }
  const myLive = await call(B, 'GET', '/v1/me/meetups')
  if (myLive.items.find((m) => m.id === today.id)?.live_state !== 'in_progress') { failed++; console.log('✗ en curso en mis quedadas') }
  await call(A, 'GET', livePath(today.id), null, 426) // sin WebSocket
  await call(C, 'GET', livePath(today.id), null, [403, 404]) // no apuntada
  await call(B, 'GET', livePath(meetup.id), null, 403) // otra quedada, sin iniciar
  const open = (uid, id) =>
    new Promise((resolve, reject) => {
      const ws = new WS(BASE.replace(/^http/, 'ws') + livePath(id), { headers: { Authorization: `Bearer dev:${uid}` } })
      const msgs = []
      const waiters = []
      ws.on('message', (d) => {
        const m = JSON.parse(String(d))
        msgs.push(m)
        for (const w of waiters.splice(0)) w()
      })
      ws.next = async (type, ms = 3000) => {
        const end = Date.now() + ms
        for (;;) {
          const i = msgs.findIndex((m) => m.type === type)
          if (i >= 0) return msgs.splice(i, 1)[0]
          if (Date.now() > end) return null
          await new Promise((r) => { waiters.push(r); setTimeout(r, 100) })
        }
      }
      ws.on('open', () => resolve(ws))
      ws.on('unexpected-response', (_q, res) => reject(new Error('live ' + res.statusCode)))
      ws.on('error', reject)
    })
  const check = (ok, msg, extra) => { if (ok) passed++; else { failed++; console.log('✗ ' + msg, extra ?? '') } }
  try {
    const wa = await open(A, today.id)
    const ha = await wa.next('hello')
    check(ha?.me === a.id && Array.isArray(ha.positions) && ha.until > 0, 'hello del directo', ha)
    const wb = await open(B, today.id)
    await wb.next('hello')
    wa.send(JSON.stringify({ type: 'pos', lat: 40.631, lng: -4.012, speed: 72, heading: 90 }))
    const pb = await wb.next('pos')
    check(pb?.user_id === a.id && pb.lat === 40.631 && pb.speed === 72 && pb.username === `ana_${run}`, 'B ve la posición de A', pb)
    wa.send(JSON.stringify({ type: 'pos', lat: 40.7, lng: -4.0 })) // demasiado seguido: se ignora
    wa.send(JSON.stringify({ type: 'pos', lat: 999, lng: -4.0 })) // fuera de rango
    check((await wb.next('pos', 800)) == null, 'posiciones seguidas o inválidas se ignoran')
    // Si A se corta, su última posición sigue visible para quien entra
    wa.close()
    await new Promise((r) => setTimeout(r, 300))
    wb.close()
    const wb2 = await open(B, today.id)
    const hb = await wb2.next('hello')
    check(hb?.positions?.some((p) => p.user_id === a.id && p.lat === 40.631), 'la última posición sigue tras cortarse', hb)
    // «Dejar de compartir» la quita para todos
    const wa2 = await open(A, today.id)
    await wa2.next('hello')
    wa2.send(JSON.stringify({ type: 'stop' }))
    const gone = await wb2.next('gone')
    check(gone?.user_id === a.id, 'dejar de compartir avisa a los demás', gone)
    const wb3 = await open(B, today.id)
    const hb3 = await wb3.next('hello')
    check(hb3 && !hb3.positions.some((p) => p.user_id === a.id), 'tras dejar de compartir ya no sale', hb3)
    // Finalizar corta a todos
    wa2.send(JSON.stringify({ type: 'pos', lat: 40.64, lng: -4.0 }))
    await wb3.next('pos')
    const fin = await call(A, 'POST', `/v1/meetups/${today.id}/finish`)
    check(fin?.live_state === 'finished' && fin.ended_at && fin.closed_at, 'finalizar quedada', fin)
    check((await wb3.next('ended')) != null, 'al finalizar todos reciben «ended»')
    // El servidor manda el cierre 4001 (el cliente lo ve en «closing» aunque el TCP tarde en cerrarse)
    await new Promise((r) => setTimeout(r, 500))
    check(wb3.readyState >= 2, 'al finalizar se cierra la conexión', wb3.readyState)
    await call(B, 'GET', livePath(today.id), null, 403)
    await call(A, 'POST', `/v1/meetups/${today.id}/start`, here, 400) // cerrada: no se vuelve a iniciar
    await call(A, 'POST', `/v1/meetups/${today.id}/finish`, null, 400)
    await call(B, 'POST', `/v1/meetups/${today.id}/checkin`, here, 400) // ya cerrada
    // Logros al cerrar: organizar (A) y asistir (B, con check-in); D grabó muy poco
    const codes = async (uid, who) => (await call(uid, 'GET', `/v1/users/${who}/achievements`)).items.map((x) => x.code)
    check((await codes(B, a.id)).includes('first_meetup_organized'), 'logro Organizador al cerrar')
    check((await codes(A, b.id)).includes('first_meetup'), 'logro Primera quedada con check-in')
    check(!(await codes(A, dd.id)).includes('first_meetup'), 'grabación demasiado corta: no cuenta como asistencia')
    // Otra quedada en otro sitio justo después: imposible llegar tan rápido
    await call(A, 'POST', `/v1/meetups/${other.id}/start`, atOther, 409)
    for (const w of [wa2, wb2]) w.close()
  } catch (e) {
    failed++
    console.log('✗ directo:', e.message)
  }
  await call(A, 'DELETE', `/v1/meetups/${today.id}`, null, 400) // ya terminada
  await call(A, 'DELETE', `/v1/meetups/${other.id}`, null, 204)
}

// --- Limpieza ---
await call(A, 'DELETE', `/v1/stories/${story.id}`, null, 204)
await call(A, 'DELETE', `/v1/meetups/${meetup.id}`, null, 204)
await call(A, 'DELETE', `/v1/posts/${post.id}`, null, 204)
await call(A, 'DELETE', `/v1/rides/${ride.ride.id}`, null, 204)
await call(B, 'DELETE', `/v1/users/${a.id}/follow`, null, 204)
await call(B, 'DELETE', '/v1/me', null, 204)

console.log(`\n${failed ? '✗' : '✓'} ${passed} comprobaciones correctas, ${failed} fallos`)
process.exit(failed ? 1 : 0)
