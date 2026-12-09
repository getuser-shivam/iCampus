const feeds = [
  {
    source: "RRM Campus",
    host: "rrmc.tu.edu.np",
    url: "https://rrmc.tu.edu.np/notices"
  },
  {
    source: "Tribhuvan University · FoHSS",
    host: "fohss.tu.edu.np",
    url: "https://fohss.tu.edu.np/notices"
  }
];

const cacheMs = 10 * 60 * 1000;
let cachedAt = 0;
let lastAttemptAt = 0;
let cachedNotices = [];

function decodeHtml(value) {
  return String(value || "")
    .replace(/&nbsp;|&#160;/gi, " ")
    .replace(/&amp;/gi, "&")
    .replace(/&quot;/gi, '"')
    .replace(/&#39;|&apos;/gi, "'")
    .replace(/&lt;/gi, "<")
    .replace(/&gt;/gi, ">")
    .replace(/&#(\d+);/g, (_, number) => String.fromCodePoint(Number(number)))
    .replace(/&#x([\da-f]+);/gi, (_, number) => String.fromCodePoint(parseInt(number, 16)));
}

function cleanText(value) {
  return decodeHtml(String(value || "")
    .replace(/<script\b[^>]*>[\s\S]*?<\/script>/gi, " ")
    .replace(/<style\b[^>]*>[\s\S]*?<\/style>/gi, " ")
    .replace(/<[^>]+>/g, " ")
    .replace(/\s+/g, " ")
    .trim());
}

function extractNotices(feed, html) {
  const results = new Map();
  const anchors = /<a\b[^>]*href\s*=\s*["']([^"']*\/notices\/(\d+)[^"']*)["'][^>]*>([\s\S]*?)<\/a>/gi;
  for (const match of html.matchAll(anchors)) {
    let url;
    try {
      url = new URL(match[1], feed.url);
    } catch {
      continue;
    }
    if (url.protocol !== "https:" || url.hostname !== feed.host || !/^\/notices\/\d+$/.test(url.pathname)) continue;
    const title = cleanText(match[3]);
    if (!title || title.length < 4 || title.length > 280) continue;
    const after = html.slice(match.index + match[0].length, match.index + match[0].length + 1200);
    const date = /20\d{2}-\d{2}-\d{2}/.exec(cleanText(after))?.[0] || "";
    const key = url.toString();
    if (!results.has(key)) {
      results.set(key, {
        date,
        source: feed.source,
        title,
        summary: "Open the original campus notice for attachments, eligibility, and current deadlines.",
        url: key
      });
    }
  }
  return [...results.values()];
}

async function readFeed(feed) {
  try {
    const response = await fetch(feed.url, {
      headers: { "accept": "text/html", "user-agent": "iCampus public notice reader/1.0" },
      signal: AbortSignal.timeout(7000)
    });
    if (!response.ok) return [];
    const html = (await response.text()).slice(0, 1_500_000);
    return extractNotices(feed, html);
  } catch {
    return [];
  }
}

async function getOfficialNotices() {
  if (cachedAt && Date.now() - cachedAt < cacheMs) {
    return { notices: cachedNotices, checkedAt: new Date(cachedAt).toISOString(), cached: true };
  }
  if (lastAttemptAt && Date.now() - lastAttemptAt < cacheMs && cachedNotices.length) {
    return { notices: cachedNotices, checkedAt: new Date(cachedAt).toISOString(), cached: true, stale: true };
  }
  lastAttemptAt = Date.now();
  const results = await Promise.all(feeds.map(readFeed));
  const byUrl = new Map();
  for (const notice of results.flat()) byUrl.set(notice.url, notice);
  const notices = [...byUrl.values()]
    .sort((a, b) => (b.date || "").localeCompare(a.date || ""))
    .slice(0, 20);
  if (notices.length) {
    cachedNotices = notices;
    cachedAt = Date.now();
    return { notices: cachedNotices, checkedAt: new Date(cachedAt).toISOString(), cached: false };
  }
  return { notices: cachedNotices, checkedAt: cachedAt ? new Date(cachedAt).toISOString() : null, cached: false, stale: true };
}

module.exports = { getOfficialNotices };
