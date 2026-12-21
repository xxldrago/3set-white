#!/usr/bin/env node
// Submit URLs to IndexNow (Yandex, Bing, Seznam, ...).
// Google does NOT support IndexNow — it discovers pages via sitemap / links.
//
// The key is public by design: it must be served from
// https://<host>/<key>.txt so the search engine can verify ownership.
//
// Usage:
//   node scripts/indexnow.mjs                 # all URLs from landing-white/sitemap.xml
//   node scripts/indexnow.mjs --dry-run       # print what would be sent
//   node scripts/indexnow.mjs --sitemap https://white.3set.online/sitemap.xml
//   node scripts/indexnow.mjs --host white.3set.online
//
// Env overrides: INDEXNOW_HOST, INDEXNOW_KEY, INDEXNOW_SITEMAP.

const DEFAULT_HOST = 'white.3set.online';
const DEFAULT_KEY = '750c5bea0822d07da11be7065192083a';
const DEFAULT_SITEMAP = 'landing-white/sitemap.xml';
const ENDPOINTS = [
  'https://api.indexnow.org/indexnow',
  'https://yandex.com/indexnow',
];
const BATCH_SIZE = 1000;

function arg(name, fallback) {
  const i = process.argv.indexOf(name);
  return i !== -1 && process.argv[i + 1] ? process.argv[i + 1] : fallback;
}

const dryRun = process.argv.includes('--dry-run');
const host = arg('--host', process.env.INDEXNOW_HOST ?? DEFAULT_HOST);
const key = arg('--key', process.env.INDEXNOW_KEY ?? DEFAULT_KEY);
const sitemap = arg('--sitemap', process.env.INDEXNOW_SITEMAP ?? DEFAULT_SITEMAP);
const keyLocation = `https://${host}/${key}.txt`;

async function loadSitemap(source) {
  if (/^https?:\/\//.test(source)) {
    const res = await fetch(source, { headers: { 'user-agent': '3set-indexnow/1.0' } });
    if (!res.ok) throw new Error(`sitemap fetch failed: ${res.status} ${source}`);
    return res.text();
  }
  const { readFile } = await import('node:fs/promises');
  return readFile(source, 'utf8');
}

function extractUrls(xml, hostName) {
  const urls = [...xml.matchAll(/<loc>\s*([^<\s]+)\s*<\/loc>/g)].map((m) => m[1]);
  const unique = [...new Set(urls)];
  const foreign = unique.filter((u) => {
    try {
      return new URL(u).host !== hostName;
    } catch {
      return true;
    }
  });
  return { urls: unique.filter((u) => !foreign.includes(u)), foreign };
}

async function postJson(endpoint, payload) {
  const res = await fetch(endpoint, {
    method: 'POST',
    headers: { 'content-type': 'application/json; charset=utf-8' },
    body: JSON.stringify(payload),
  });
  const body = (await res.text()).slice(0, 300);
  return { endpoint, status: res.status, body };
}

async function main() {
  const xml = await loadSitemap(sitemap);
  const { urls, foreign } = extractUrls(xml, host);
  if (foreign.length) {
    console.warn(`skipped ${foreign.length} URLs from other hosts, e.g. ${foreign[0]}`);
  }
  if (!urls.length) throw new Error(`no URLs for ${host} in ${sitemap}`);

  console.log(`host: ${host}`);
  console.log(`key location: ${keyLocation}`);
  console.log(`urls: ${urls.length} from ${sitemap}`);

  if (!dryRun) {
    const check = await fetch(keyLocation, { redirect: 'follow' });
    const text = check.ok ? (await check.text()).trim() : '';
    if (!check.ok || text !== key) {
      throw new Error(
        `key file is not published at ${keyLocation} (status ${check.status}). Deploy landing-white first.`,
      );
    }
    console.log('key file verified OK');
  }

  for (let i = 0; i < urls.length; i += BATCH_SIZE) {
    const batch = urls.slice(i, i + BATCH_SIZE);
    const payload = { host, key, keyLocation, urlList: batch };
    if (dryRun) {
      console.log(`[dry-run] ${batch.length} urls -> ${ENDPOINTS.join(', ')} (first: ${batch[0]})`);
      continue;
    }
    for (const endpoint of ENDPOINTS) {
      const { status, body } = await postJson(endpoint, payload);
      const ok = status === 200 || status === 202;
      console.log(`${ok ? 'OK ' : 'ERR'} ${endpoint} batch ${i / BATCH_SIZE + 1}: HTTP ${status}${body ? ` ${body}` : ''}`);
    }
  }
  console.log(dryRun ? 'dry run complete' : 'submission complete');
}

main().catch((err) => {
  console.error(`indexnow failed: ${err.message}`);
  process.exit(1);
});
