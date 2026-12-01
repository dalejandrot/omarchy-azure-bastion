// Pure logic for the Azure Bastion panel (tested with node: test/model.test.js).
// Every user-facing string goes through `tr` (Commons.Translations in the panel,
// a tiny catalog reader in the tests): tr.t(key) and tr.tn(key, count).

function fmt(s) {
  var out = String(s)
  for (var i = 1; i < arguments.length; i++) out = out.split("%" + i).join(String(arguments[i]))
  return out
}

function emptySnapshot() {
  return {
    az: true,
    bastionExtension: true,
    rdpClient: "",
    configPath: "~/.config/azure-bastion/connections.json",
    configError: "",
    auth: { state: "unknown", checkedAt: 0, expiresOn: 0, message: "", stale: true, user: "", subscriptionName: "" },
    colors: { green: "#3fb950", blue: "#58a6ff" },
    connections: []
  }
}

function parseStatus(text) {
  var base = emptySnapshot()
  var raw = String(text || "").trim()
  if (!raw) return base
  var lines = raw.split("\n")
  var data
  try { data = JSON.parse(lines[lines.length - 1]) } catch (e) {
    base.configError = "badOutput"
    return base
  }
  for (var k in data) base[k] = data[k]
  if (!Array.isArray(base.connections)) base.connections = []
  for (var i = 0; i < base.connections.length; i++) {
    var c = base.connections[i]
    if (!Array.isArray(c.problems)) c.problems = []
    if (typeof c.error !== "string") c.error = ""
  }
  if (!base.auth || typeof base.auth !== "object") base.auth = emptySnapshot().auth
  if (!base.colors || typeof base.colors !== "object") base.colors = emptySnapshot().colors
  return base
}

function activeCount(snap) {
  var n = 0
  var list = (snap && snap.connections) || []
  for (var i = 0; i < list.length; i++) if (list[i].active) n++
  return n
}

function connectionErrors(snap) {
  var n = 0
  var list = (snap && snap.connections) || []
  for (var i = 0; i < list.length; i++) if (list[i].error) n++
  return n
}

function sessionBad(auth) {
  var s = auth && auth.state
  return s === "expired" || s === "logged_out" || s === "no_cli"
}

// Bar icon state:
//   "error"  → urgent color: az session expired, or a tunnel failed / dropped
//   "active" → active color: at least one tunnel is up and nothing is failing
//   "idle"   → regular bar color
function barState(snap) {
  if (sessionBad(snap && snap.auth) || connectionErrors(snap) > 0) return "error"
  if (activeCount(snap) > 0) return "active"
  return "idle"
}

// "Green" | "Blue" | "Accent" setting → color string, or "" to use the theme accent.
function activeColor(snap, choice) {
  var colors = (snap && snap.colors) || emptySnapshot().colors
  if (choice === "Blue") return colors.blue
  if (choice === "Accent") return ""
  return colors.green
}

// Call az get-access-token? When never checked, when the cache is old, or
// when the cached access token already expired.
function authNeedsCheck(auth, nowSec) {
  if (!auth) return true
  if (auth.state !== "valid") return true
  if (auth.stale) return true
  var now = nowSec || Math.floor(Date.now() / 1000)
  if (auth.expiresOn > 0 && auth.expiresOn < now + 120) return true
  return now - (auth.checkedAt || 0) > 300
}

function pad(n) { return n < 10 ? "0" + n : String(n) }

function clock(epochSec) {
  if (!epochSec) return ""
  var d = new Date(epochSec * 1000)
  return pad(d.getHours()) + ":" + pad(d.getMinutes())
}

function ago(epochSec, tr, nowSec) {
  if (!epochSec) return tr.t("time.never")
  var s = Math.max(0, (nowSec || Math.floor(Date.now() / 1000)) - epochSec)
  if (s < 60) return fmt(tr.t("time.seconds"), s)
  if (s < 3600) return fmt(tr.t("time.minutes"), Math.floor(s / 60))
  return fmt(tr.t("time.hours"), Math.floor(s / 3600))
}

function authTitle(auth, checking, tr) {
  if (checking) return tr.t("auth.checking")
  switch (auth && auth.state) {
    case "valid": return auth.user ? fmt(tr.t("auth.validUser"), auth.user) : tr.t("auth.valid")
    case "expired": return tr.t("auth.expired")
    case "logged_out": return tr.t("auth.loggedOut")
    case "no_cli": return tr.t("auth.noCli")
    default: return tr.t("auth.unknown")
  }
}

function authDetail(auth, tr, nowSec) {
  if (!auth) return ""
  var parts = []
  if (auth.subscriptionName) parts.push(auth.subscriptionName)
  if (auth.state === "valid" && auth.expiresOn) parts.push(fmt(tr.t("auth.tokenUntil"), clock(auth.expiresOn)))
  parts.push(fmt(tr.t("auth.checked"), ago(auth.checkedAt, tr, nowSec)))
  var line = parts.join(" · ")
  if (auth.message && auth.state !== "valid") line += "\n" + auth.message
  return line
}

function subtitle(snap, tr) {
  var n = activeCount(snap)
  var total = (snap.connections || []).length
  if (total === 0) return tr.t("subtitle.none")
  var s = fmt(tr.tn("subtitle.connections", total), total)
  if (n > 0) s += " · " + fmt(tr.tn("subtitle.tunnels", n), n)
  return s
}

function environmentWarning(snap, tr) {
  if (snap.configError) return tr.t("env.badConfig")
  if (!snap.az) return tr.t("env.noAz")
  if (!snap.bastionExtension) return tr.t("env.noExtension")
  for (var i = 0; i < snap.connections.length; i++) {
    if (snap.connections[i].type === "rdp" && !snap.rdpClient) return tr.t("env.noRdp")
  }
  return ""
}

function typeGlyph(type) {
  if (type === "rdp") return ""     // monitor
  if (type === "tunnel") return ""  // arrows
  return ""                         // terminal
}

function typeLabel(type, tr) {
  if (type === "rdp") return tr.t("type.rdp")
  if (type === "tunnel") return tr.t("type.tunnel")
  return tr.t("type.ssh")
}

// Inactive, well-configured tunnel/RDP → ask for ports before connecting (when enabled).
function needsPortPrompt(c) {
  return !!c && (c.type === "tunnel" || c.type === "rdp") && !c.active && !(c.problems && c.problems.length)
}

function defaultRemotePort(c) {
  if (c && c.resourcePort) return Number(c.resourcePort)
  return c && c.type === "rdp" ? 3389 : 22
}

// Proposed local port: the configured one, the free one suggested by the backend, or base + (remote % 1000).
function defaultLocalPort(c, base) {
  if (c && c.localPort) return Number(c.localPort)
  if (c && c.suggestedPort) return Number(c.suggestedPort)
  return (base || 50000) + (defaultRemotePort(c) % 1000)
}

// "" when valid, otherwise the catalog key of the error.
function portError(remote, local) {
  var r = Number(remote), l = Number(local)
  if (!(r >= 1 && r <= 65535) || Math.floor(r) !== r) return "ports.errRemote"
  if (!(l >= 1024 && l <= 65535) || Math.floor(l) !== l) return "ports.errLocal"
  return ""
}

function rowDetail(c, tr) {
  if (c.problems && c.problems.length) {
    var p = []
    for (var i = 0; i < c.problems.length; i++) p.push(tr.t("problem." + c.problems[i]))
    return "⚠ " + p.join(", ")
  }
  if (c.error && !c.active) return "⚠ " + c.error
  var parts = [typeLabel(c.type, tr)]
  if (c.group) parts.push(c.group)
  if (c.target) parts.push(c.target + (c.type !== "ssh" && c.resourcePort ? ":" + c.resourcePort : ""))
  if (c.active && c.localPort) parts.push(fmt(tr.t("row.activeOn"), c.localPort))
  else if (c.description) parts.push(c.description)
  return parts.join(" · ")
}

function actionGlyph(c) {
  if (c.problems && c.problems.length) return ""
  if (c.active) return ""
  if (c.error) return ""
  return c.type === "ssh" ? "" : ""
}

function actionTooltip(c, tr) {
  if (c.problems && c.problems.length) return tr.t("action.edit")
  if (c.active) return tr.t("action.disconnect")
  if (c.error) return tr.t("action.retry")
  if (c.type === "ssh") return tr.t("action.ssh")
  if (c.type === "rdp") return tr.t("action.rdp")
  return tr.t("action.tunnel")
}

if (typeof module !== "undefined") {
  module.exports = {
    fmt: fmt, emptySnapshot: emptySnapshot, parseStatus: parseStatus, activeCount: activeCount,
    connectionErrors: connectionErrors, sessionBad: sessionBad, barState: barState, activeColor: activeColor,
    authNeedsCheck: authNeedsCheck, authTitle: authTitle, authDetail: authDetail, subtitle: subtitle,
    environmentWarning: environmentWarning, typeGlyph: typeGlyph, typeLabel: typeLabel,
    needsPortPrompt: needsPortPrompt, defaultRemotePort: defaultRemotePort, defaultLocalPort: defaultLocalPort,
    portError: portError, rowDetail: rowDetail, actionGlyph: actionGlyph, actionTooltip: actionTooltip
  }
}
