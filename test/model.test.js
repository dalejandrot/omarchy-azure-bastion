const assert = require("assert")
const path = require("path")
const M = require("../Model.js")

// Minimal stand-in for Commons.Translations, reading the real English catalog.
const en = require(path.join(__dirname, "..", "i18n", "en.json"))
const tr = {
  t: (k) => (typeof en[k] === "object" ? en[k].other : en[k]) ?? k,
  tn: (k, n) => (typeof en[k] === "object" ? (n === 1 ? en[k].one : en[k].other) : en[k]) ?? k
}

const now = 1_800_000_000
const s = M.parseStatus('{"auth":{"state":"valid","expiresOn":' + (now + 3000) + ',"checkedAt":' + (now - 10) + ',"stale":false,"user":"me@example.com"},"connections":[{"name":"a","type":"rdp","active":true,"localPort":53389,"target":"vm","resourcePort":3389}]}')
assert.equal(M.activeCount(s), 1)
assert.equal(M.sessionBad(s.auth), false)
assert.equal(M.authNeedsCheck(s.auth, now), false)
assert.equal(M.authNeedsCheck({ ...s.auth, expiresOn: now + 60 }, now), true)
assert.equal(M.authNeedsCheck({ ...s.auth, checkedAt: now - 600 }, now), true)
assert.equal(M.sessionBad({ state: "expired" }), true)
assert.match(M.rowDetail(s.connections[0], tr), /127\.0\.0\.1:53389/)
assert.deepEqual(M.parseStatus("garbage").connections, [])
assert.match(M.environmentWarning({ ...s, rdpClient: "" }, tr), /xfreerdp3/)

// Texts
assert.equal(M.authTitle(s.auth, false, tr), "Signed in · me@example.com")
assert.equal(M.authTitle(s.auth, true, tr), "Checking Azure session…")
assert.equal(M.subtitle(s, tr), "1 CONNECTION · 1 ACTIVE TUNNEL")
assert.match(M.authDetail(s.auth, tr, now), /checked 10 s ago/)
assert.equal(M.rowDetail({ name: "b", type: "tunnel", problems: ["missingBastion", "missingTarget"] }, tr), "⚠ missing bastion, missing targetResourceId/targetIp")
assert.equal(M.actionTooltip({ type: "rdp", problems: [] }, tr), "Open tunnel and remote desktop")

// Icon state: active color with a tunnel, urgent only on problems.
assert.equal(M.barState(s), "active")
assert.equal(M.barState(M.parseStatus('{"auth":{"state":"valid"},"connections":[]}')), "idle")
assert.equal(M.barState({ ...s, auth: { state: "expired" } }), "error")
assert.equal(M.barState(M.parseStatus('{"auth":{"state":"valid"},"connections":[{"name":"b","type":"tunnel","active":false,"error":"dropped"}]}')), "error")
assert.equal(M.barState(M.parseStatus('{"auth":{"state":"unknown"},"connections":[{"name":"b","active":true}]}')), "active")
assert.equal(M.activeColor({ colors: { green: "#0f0", blue: "#00f" } }, "Green"), "#0f0")
assert.equal(M.activeColor({ colors: { green: "#0f0", blue: "#00f" } }, "Blue"), "#00f")
assert.equal(M.activeColor({ colors: { green: "#0f0", blue: "#00f" } }, "Accent"), "")

// Ports
const t = { type: "tunnel", resourcePort: 5432, suggestedPort: 50433, active: false, problems: [] }
assert.equal(M.needsPortPrompt(t), true)
assert.equal(M.needsPortPrompt({ ...t, type: "ssh" }), false)
assert.equal(M.needsPortPrompt({ ...t, active: true }), false)
assert.equal(M.defaultRemotePort({ type: "rdp" }), 3389)
assert.equal(M.defaultLocalPort(t), 50433)
assert.equal(M.defaultLocalPort({ ...t, localPort: 55432 }), 55432)
assert.equal(M.defaultLocalPort({ type: "tunnel", resourcePort: 5432 }, 40000), 40432)
assert.equal(M.portError(5432, 55432), "")
assert.equal(M.portError(0, 55432), "ports.errRemote")
assert.equal(M.portError(22, 80), "ports.errLocal")
