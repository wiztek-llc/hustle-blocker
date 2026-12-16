// Reads what a person would read on the page (title, headings, the main text, a video's title, channel and
// description), not the HTML or the URL, and sends it to Hustle Blocker to judge against your goal.
(() => {
  if (window.__hustle) return; window.__hustle = true;
  const clean = s => (s || "").replace(/\s+/g, " ").trim();
  const meta = n => clean(document.querySelector(`meta[property="${n}"],meta[name="${n}"]`)?.content);
  const texts = (sel, max) => [...document.querySelectorAll(sel)].map(e => clean(e.innerText || e.textContent))
    .filter(t => t.length > 1).slice(0, max);

  function read() {
    const parts = [];
    const h = location.hostname;
    if (/youtube\.com$/.test(h)) {
      parts.push("Video: " + (clean(document.querySelector("ytd-watch-metadata h1, h1.ytd-watch-metadata, #title h1")?.innerText) || document.title.replace(/ - YouTube$/, "")));
      parts.push("Channel: " + clean(document.querySelector("#owner #channel-name, ytd-channel-name")?.innerText));
      parts.push("Description: " + clean(document.querySelector("#description-inline-expander, #description")?.innerText).slice(0, 600));
      const sq = new URLSearchParams(location.search).get("search_query"); if (sq) parts.push("Search: " + sq);
    }
    const d = meta("og:description") || meta("description"); if (d) parts.push("About: " + d);
    const heads = texts("h1, h2, [role=heading]", 12); if (heads.length) parts.push("Headings: " + heads.join(" | "));
    const main = document.querySelector("main, [role=main], article, #content") || document.body;
    parts.push("Text: " + clean(main?.innerText).slice(0, 1800));
    return clean(parts.join("\n")).slice(0, 3000);
  }

  let last = "";
  function send() {
    const url = location.href;
    const sig = url + "|" + document.title;
    if (sig === last) return;
    last = sig;
    chrome.runtime.sendMessage({ type: "page", url, title: document.title, text: read() }).catch(() => {});
  }
  // Wait for the page to fill in, then again whenever a single-page app changes the address or title.
  setTimeout(send, 1500);
  let href = location.href, title = document.title;
  setInterval(() => {
    if (location.href !== href || document.title !== title) {
      href = location.href; title = document.title;
      last = "";
      setTimeout(send, 1800);
    }
  }, 700);
})();
