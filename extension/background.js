// Hustle Blocker for Chrome. Before a gated page loads: no pass means it goes to the robot. On a pass, the page loads,
// the content script reads its text, and the Mac app judges that text against your goal. Home pages are never judged.
const APP = "http://127.0.0.1:47321";
let domains = [];
let sitesAt = 0;
const okCache = new Map();

async function refreshSites() {
  try {
    const j = await (await fetch(APP + "/api/sites")).json();
    domains = j.domains || [];
    sitesAt = Date.now();
    await chrome.storage.local.set({ domains });
  } catch (e) {
    if (!domains.length) domains = (await chrome.storage.local.get("domains")).domains || [];
  }
}
function gated(host) {
  host = host.toLowerCase().replace(/^www\./, "");
  return domains.some(d => host === d || host.endsWith("." + d));
}
async function beat() { try { await fetch(APP + "/api/heartbeat", { method: "POST" }); } catch (e) {} }

async function ask(tabId, url, phase, title, text) {
  let u;
  try { u = new URL(url); } catch (e) { return; }
  if (!/^https?:$/.test(u.protocol) || u.hostname === "127.0.0.1" || u.hostname === "localhost") return;
  if (!domains.length || Date.now() - sitesAt > 300000) await refreshSites();
  if (!gated(u.hostname)) return;
  const key = phase + "|" + u.origin + u.pathname + u.search + "|" + (title || "");
  const t = okCache.get(key);
  if (t && Date.now() - t < 120000) return;
  let j;
  try {
    j = await (await fetch(APP + "/api/check", {
      method: "POST", headers: { "content-type": "application/json" },
      body: JSON.stringify({ url, phase, title: title || "", text: text || "" })
    })).json();
  } catch (e) {
    chrome.tabs.update(tabId, { url: chrome.runtime.getURL("offline.html") + "?url=" + encodeURIComponent(url) });
    return;
  }
  if (j.allow) { okCache.set(key, Date.now()); return; }
  const q = new URLSearchParams({ url, reason: j.reason || "nopass", why: j.why || "" });
  chrome.tabs.update(tabId, { url: APP + "/gate?" + q.toString() });
}

chrome.webNavigation.onBeforeNavigate.addListener(d => { if (d.frameId === 0) ask(d.tabId, d.url, "nav"); });
chrome.runtime.onMessage.addListener((m, sender) => {
  if (m?.type === "page" && sender.tab && sender.frameId === 0) ask(sender.tab.id, m.url, "content", m.title, m.text);
});
chrome.alarms.create("beat", { periodInMinutes: 0.5 });
chrome.alarms.onAlarm.addListener(a => { if (a.name === "beat") { beat(); refreshSites(); } });
chrome.runtime.onStartup.addListener(() => { beat(); refreshSites(); });
chrome.runtime.onInstalled.addListener(() => { beat(); refreshSites(); });
beat();
refreshSites();
