// Proxy de https://rodada-api.pages.dev hacia el Worker rodada-api (binding de servicio API).
export default {
  async fetch(request, env) {
    return env.API.fetch(request)
  },
}
