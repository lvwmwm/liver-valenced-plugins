(function (exports) {
  var finders = valenced.modules.finders
  var native = valenced.modules.native
  var Tokens = null

  function shade(hex, factor) {
    if (typeof hex !== 'string' || !/^#[0-9a-f]{6}/i.test(hex)) return null
    var r = parseInt(hex.slice(1, 3), 16) / 255
    var g = parseInt(hex.slice(3, 5), 16) / 255
    var b = parseInt(hex.slice(5, 7), 16) / 255
    var mix = function (c) {
      return Math.round(Math.max(0, Math.min(1, c * (1 - factor))) * 255)
        .toString(16)
        .padStart(2, '0')
    }
    return '#' + mix(r) + mix(g) + mix(b)
  }

  function apply() {
    if (!Tokens) return
    var store = valenced.discord.flux.Stores.ThemeStore
    var theme = store && store.theme ? store.theme : 'dark'
    var colors = Tokens.colors || {}
    var internal = Tokens.internal
    if (!internal || typeof internal.resolveSemanticColor !== 'function') return

    var token = colors.CHANNEL_BACKGROUND_DEFAULT || colors.BACKGROUND_BASE_LOWER
    if (!token) return
    var resolved = internal.resolveSemanticColor(theme, token)
    var base = shade(resolved, 0.08) || (theme === 'light' ? '#e9e9eb' : '#222222')
    var color = base + '66'

    native.callNativeMethodSync('liver.chat-bubbles.setAppearance', [
      JSON.stringify({ color: color, opacity: 0.4, radius: 16, horizontalPadding: 14, verticalPadding: 10, blur: 0, layout: 'dynamic', continuousCorners: true }),
    ])
  }

  exports.default = plugin({
    start({ cleanup }) {
      cleanup(
        finders.getModules(
          finders.filters.withProps('RawColor', 'SemanticColor'),
          mod => {
            Tokens = mod.default || mod
            apply()
          },
          { cached: true },
        ),
      )
      var store = valenced.discord.flux.Stores.ThemeStore
      if (store && typeof store.addChangeListener === 'function') {
        store.addChangeListener(apply)
        cleanup(() => store.removeChangeListener(apply))
      }
      apply()
    },
    stop({ plugin }) {
      plugin.requireReload()
    },
  })

  return exports
})({})
