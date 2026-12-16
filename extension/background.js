// Hustle Blocker for Chrome: sends gated pages to the Mac app's robot, and checks every page you open
// on a pass against the goal you gave. The Mac app keeps social sites blocked whenever this goes quiet.
const APP = "http://127.0.0.1:47321";
let domains = [];
let sitesAt = 0;
const allowed = new Map();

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

async function check(tabId, url, title) {
  let u;
  try { u = new URL(url); } catch (e) { return; }
  if (!/^https?:$/.test(u.protocol) || u.hostname === "127.0.0.1" || u.hostname === "localhost") return;
  if (!domains.length || Date.now() - sitesAt > 300000) await refreshSites();
  if (!gated(u.hostname)) return;
  const key = u.origin + u.pathname + u.search + (title ? "\u0001" + title : "");
  const t = allowed.get(key);
  if (t && Date.now() - t < 60000) return;
  let j;
  try {
    j = await (await fetch(APP + "/api/check", {
      method: "POST", headers: { "content-type": "application/json" },
      body: JSON.stringify({ url, title: title || "" })
    })).json();
  } catch (e) {
    chrome.tabs.update(tabId, { url: chrome.runtime.getURL("offline.html") + "?url=" + encodeURIComponent(url) });
    return;
  }
  if (j.allow) { allowed.set(key, Date.now()); return; }
  const q = new URLSearchParams({ url, reason: j.reason || "nopass", why: j.why || "" });
  chrome.tabs.update(tabId, { url: APP + "/gate?" + q.toString() });
}

chrome.webNavigation.onBeforeNavigate.addListener(d => { if (d.frameId === 0) check(d.tabId, d.url); });
chrome.webNavigation.onHistoryStateUpdated.addListener(d => { if (d.frameId === 0) check(d.tabId, d.url); });
chrome.tabs.onUpdated.addListener((tabId, info, tab) => {
  if (info.title && tab.url) check(tabId, tab.url, info.title);
});
chrome.alarms.create("beat", { periodInMinutes: 0.5 });
chrome.alarms.onAlarm.addListener(a => { if (a.name === "beat") { beat(); refreshSites(); } });
chrome.runtime.onStartup.addListener(() => { beat(); refreshSites(); });
chrome.runtime.onInstalled.addListener(() => { beat(); refreshSites(); });
beat();
refreshSites();
