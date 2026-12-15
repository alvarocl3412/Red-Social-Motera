import { DurableObject } from 'cloudflare:workers'

/**
 * Ubicación en directo de una quedada: un Durable Object por quedada.
 *
 * - Cada motero se conecta por WebSocket (API de hibernación: mientras nadie
 *   manda nada, el objeto duerme y no gasta).
 * - Solo se guarda la ÚLTIMA posición de cada uno, y solo mientras dura la
 *   quedada. Nada va a D1: no queda historial.
 * - Quien solo mira el mapa no envía nada; quien comparte envía su posición.
 *
 * Mensajes del cliente:  {type:'pos', lat, lng, speed?, heading?}  ·  {type:'stop'}
 * Mensajes del servidor: {type:'hello', me, until, positions:[…]}
 *                        {type:'pos', …LivePosition} · {type:'gone', user_id} · {type:'ended'}
 */

/** Quien se conecta (lo pone el Worker tras comprobar token, App Check y permisos). */
export type LiveUser = {
  id: string
  username: string
  display_name: string
  avatar_url: string | null
  /** Usuarios bloqueados con él en cualquier sentido: ni se ven ni los ve. */
  hide: string[]
  /** Fin de la ventana de la quedada (segundos Unix). */
  until: number
}

export type LivePosition = {
  user_id: string
  username: string
  display_name: string
  avatar_url: string | null
  lat: number
  lng: number
  speed: number | null
  heading: number | null
  /** Milisegundos Unix. */
  ts: number
}

type Attachment = LiveUser & {
  connectedAt: number
  lastAt: number
  pos: LivePosition | null
}

/** Una posición deja de enseñarse 10 minutos después de la última. */
export const LIVE_MAX_AGE_MS = 10 * 60 * 1000
/** Como mucho, una posición cada 4 segundos por persona (el resto se ignora). */
const MIN_INTERVAL_MS = 4000
/** El token de Firebase dura 1 hora: tras ese rato se pide reconectar. */
const REAUTH_MS = 60 * 60 * 1000

/** Cierres que la app entiende. */
export const CLOSE_ENDED = 4001 // la quedada ha terminado: no reconectar
export const CLOSE_REAUTH = 4002 // vuelve a conectar con token nuevo
export const CLOSE_REPLACED = 4003 // te has conectado desde otro sitio

const num = (v: unknown, min: number, max: number) =>
  typeof v === 'number' && Number.isFinite(v) && v >= min && v <= max ? v : null

export class MeetupLive extends DurableObject {
  async fetch(request: Request): Promise<Response> {
    // El organizador ha finalizado (o cancelado) la quedada.
    if (new URL(request.url).pathname === '/end') {
      await this.alarm()
      await this.ctx.storage.deleteAlarm()
      return new Response(null, { status: 204 })
    }
    if (request.headers.get('Upgrade')?.toLowerCase() !== 'websocket') {
      return new Response('Expected WebSocket', { status: 426 })
    }
    const raw = request.headers.get('X-Live-User')
    if (!raw) return new Response('Missing user', { status: 400 })
    const user = JSON.parse(raw) as LiveUser

    // Una sola conexión por persona: la nueva sustituye a la anterior.
    for (const old of this.ctx.getWebSockets(user.id)) {
      try {
        old.close(CLOSE_REPLACED, 'replaced')
      } catch {}
    }

    const pair = new WebSocketPair()
    const [client, server] = Object.values(pair)
    this.ctx.acceptWebSocket(server, [user.id])
    const now = Date.now()
    const att: Attachment = { ...user, connectedAt: now, lastAt: 0, pos: null }
    server.serializeAttachment(att)

    // Al acabar la quedada se cierra todo y se borra lo guardado.
    // (Se recalcula en cada conexión por si el organizador cambió la hora.)
    const end = user.until * 1000 + 60_000
    if ((await this.ctx.storage.getAlarm()) !== end) await this.ctx.storage.setAlarm(end)

    server.send(
      JSON.stringify({
        type: 'hello',
        me: user.id,
        until: user.until,
        positions: await this.snapshot(att),
      }),
    )
    return new Response(null, { status: 101, webSocket: client })
  }

  /** Últimas posiciones visibles para [viewer] (de los conectados y de los que se cortaron hace poco). */
  private async snapshot(viewer: Attachment): Promise<LivePosition[]> {
    const now = Date.now()
    const out = new Map<string, LivePosition>()
    const stored = await this.ctx.storage.list<LivePosition>({ prefix: 'p:' })
    for (const p of stored.values()) out.set(p.user_id, p)
    for (const ws of this.ctx.getWebSockets()) {
      const a = ws.deserializeAttachment() as Attachment | null
      if (a?.pos) out.set(a.id, a.pos)
    }
    return [...out.values()].filter(
      (p) => p.user_id !== viewer.id && now - p.ts < LIVE_MAX_AGE_MS && !this.hidden(viewer, p.user_id),
    )
  }

  private hidden(a: Attachment | LiveUser, otherId: string) {
    return a.hide.includes(otherId)
  }

  /** Envía [msg] a todos menos a [from] y a quien tenga bloqueado o le bloquee. */
  private broadcast(from: Attachment, msg: unknown) {
    const text = JSON.stringify(msg)
    for (const ws of this.ctx.getWebSockets()) {
      const a = ws.deserializeAttachment() as Attachment | null
      if (!a || a.id === from.id || this.hidden(a, from.id) || this.hidden(from, a.id)) continue
      try {
        ws.send(text)
      } catch {}
    }
  }

  async webSocketMessage(ws: WebSocket, message: string | ArrayBuffer) {
    const a = ws.deserializeAttachment() as Attachment
    const now = Date.now()
    if (now > a.until * 1000) {
      ws.send(JSON.stringify({ type: 'ended' }))
      ws.close(CLOSE_ENDED, 'ended')
      return
    }
    if (now - a.connectedAt > REAUTH_MS) {
      ws.close(CLOSE_REAUTH, 'reauth')
      return
    }
    if (typeof message !== 'string' || message.length > 500) return
    let m: Record<string, unknown>
    try {
      m = JSON.parse(message)
    } catch {
      return
    }
    if (m.type === 'stop') {
      a.pos = null
      ws.serializeAttachment(a)
      await this.ctx.storage.delete(`p:${a.id}`)
      this.broadcast(a, { type: 'gone', user_id: a.id })
      return
    }
    if (m.type !== 'pos') return
    const lat = num(m.lat, -90, 90)
    const lng = num(m.lng, -180, 180)
    if (lat == null || lng == null) return
    if (now - a.lastAt < MIN_INTERVAL_MS) return
    const pos: LivePosition = {
      user_id: a.id,
      username: a.username,
      display_name: a.display_name,
      avatar_url: a.avatar_url,
      lat,
      lng,
      speed: num(m.speed, 0, 400),
      heading: num(m.heading, 0, 360),
      ts: now,
    }
    a.lastAt = now
    a.pos = pos
    ws.serializeAttachment(a)
    this.broadcast(a, { type: 'pos', ...pos })
  }

  async webSocketClose(ws: WebSocket, code: number) {
    const a = ws.deserializeAttachment() as Attachment | null
    // Si se corta (túnel, sin cobertura) su última posición sigue 10 minutos.
    if (a?.pos && code !== CLOSE_REPLACED && code !== CLOSE_ENDED) await this.ctx.storage.put(`p:${a.id}`, a.pos)
    try {
      ws.close(code === 1005 ? 1000 : code, 'bye')
    } catch {}
  }

  async webSocketError(ws: WebSocket) {
    await this.webSocketClose(ws, 1011)
  }

  /** Fin de la quedada: se cierra todo y no queda nada guardado. */
  async alarm() {
    for (const ws of this.ctx.getWebSockets()) {
      try {
        const a = ws.deserializeAttachment() as Attachment | null
        if (a) ws.serializeAttachment({ ...a, pos: null })
        ws.send(JSON.stringify({ type: 'ended' }))
        ws.close(CLOSE_ENDED, 'ended')
      } catch {}
    }
    await this.ctx.storage.deleteAll()
  }
}
