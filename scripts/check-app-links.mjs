// App-link association smoke check: both well-known files must be reachable as
// JSON and must not still carry a placeholder identity. Apple and Google fetch
// these exact URLs, so a proxy rule that adds a redirect, rewrites the type or
// serves a stale file breaks verification silently otherwise.
//
// Every host the app claims (Android intent-filter hosts + iOS associated
// domains) is checked: Google and Apple fetch the association files from each
// host on their own, so a 404 on the apex is a real regression even when the
// cabinet host answers fine.
//
// Usage:
//   node scripts/check-app-links.mjs                       # all claimed hosts
//   node scripts/check-app-links.mjs http://127.0.0.1:3001 # one origin (triage)
//   APP_LINKS_BASE_URL=https://dash.3set.online APP_LINKS_TIMEOUT_MS=90000 \
//     node scripts/check-app-links.mjs
//
// A failed run also DMs the admins through the Bot API (BOT_TOKEN +
// ADMIN_TELEGRAM_IDS from .env/.env.local, TELEGRAM_API_ROOT honoured; set
// APP_LINKS_NOTIFY=0 to silence). Secrets are never printed.
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

// Where the app declares which hosts it handles. Keep both sources: dropping a
// host from one platform is how a stale file stays unnoticed on the other.
const REPO_ROOT = fileURLToPath(new URL('..', import.meta.url));
const HOST_SOURCES = [
  {
    file: 'mobile/android/app/src/main/AndroidManifest.xml',
    // Only https intent-filters: the custom scheme (`three-set-vpn://auth`)
    // also carries android:host, and "auth" is not a fetchable web origin.
    extract: (text) =>
      [...text.matchAll(/<intent-filter\b[\s\S]*?<\/intent-filter>/g)]
        .filter((filter) => /android:scheme="https"/.test(filter[0]))
        .flatMap((filter) => [...filter[0].matchAll(/android:host="([^"]+)"/g)])
        .map((match) => match[1]),
  },
  {
    file: 'mobile/ios/Runner/Runner.entitlements',
    extract: (text) =>
      [...text.matchAll(/<string>applinks:([^<\s]+)<\/string>/g)].map((match) => match[1]),
  },
];

function discoverHosts() {
  const hosts = new Set();
  for (const source of HOST_SOURCES) {
    let text;
    try {
      text = readFileSync(join(REPO_ROOT, source.file), 'utf8');
    } catch (err) {
      console.warn(
        `APP_LINKS_WARN: cannot read ${source.file} (${err?.code ?? err?.message ?? err})`,
      );
      continue;
    }
    for (const raw of source.extract(text)) {
      // A web host always has a dot; anything else is not an origin Apple or
      // Google could fetch an association file from.
      const host = raw.trim().toLowerCase();
      if (host.includes('.')) hosts.add(host);
    }
  }
  return [...hosts].sort();
}
// One hung connection must not hang the hourly cron: every request aborts on
// its own, and the outer deadline stops retrying.
const REQUEST_TIMEOUT_MS = Number(process.env.APP_LINKS_REQUEST_TIMEOUT_MS ?? 15000);
const NOTIFY_TIMEOUT_MS = Number(process.env.APP_LINKS_NOTIFY_TIMEOUT_MS ?? 10000);
const FILES = [
  '/.well-known/assetlinks.json',
  '/.well-known/apple-app-site-association',
];
// Placeholders a fresh checkout ships until the Play/Apple identities are known.
const PLACEHOLDER = /\b(TEAMID|REPLACE_WITH[A-Z0-9_]*)\b/;
// deploy.sh sets this while the identities are still pending: a placeholder is
// then reported but not fatal, so a deploy cannot silently ship a wrong status,
// type or redirect while the known-pending ids stay visible in the log.
const allowPlaceholders = process.env.APP_LINKS_ALLOW_PLACEHOLDERS === '1';

// An explicit origin wins over discovery: it is how a local container or a
// single host is triaged without demanding the mobile projects exist.
const explicitBase = (process.argv[2] || process.env.APP_LINKS_BASE_URL || '').replace(/\/+$/, '');
const bases = explicitBase
  ? [explicitBase]
  : discoverHosts().map((host) => `https://${host}`);
const timeoutMs = Number(process.env.APP_LINKS_TIMEOUT_MS ?? 60000);

function wait(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

async function fetchFile(url, timeoutMs) {
  // Manual redirects: Apple rejects a redirect here, so it must fail the check
  // instead of being followed to a happy 200.
  const res = await fetch(url, {
    redirect: 'manual',
    signal: AbortSignal.timeout(timeoutMs),
  });
  return { res, raw: await res.text() };
}

// Node reports every network failure as `TypeError: fetch failed` and keeps the
// errno on `cause`, sometimes one level deeper inside an AggregateError, so the
// log has to walk that chain or it only ever prints "fetch failed".
function errorCode(err) {
  const seen = new Set();
  const visit = (e) => {
    if (!e || typeof e !== 'object' || seen.has(e)) return null;
    seen.add(e);
    if (typeof e.code === 'string' && e.code) return e.code;
    for (const next of [e.cause, ...(Array.isArray(e.errors) ? e.errors : [])]) {
      const found = visit(next);
      if (found) return found;
    }
    return null;
  };
  return visit(err);
}

// Only these failures can heal within a deploy: a dropped connection while the
// container restarts, a slow DNS answer, a timeout. Everything else — a refused
// port, an unknown host, a blocked port — is definitive and is reported on the
// first attempt instead of retrying until the deadline (a dead endpoint used to
// take 2 × 60s).
const TRANSIENT_NETWORK_ERRORS = new Set([
  'ECONNRESET',
  'ETIMEDOUT',
  'EPIPE',
  'EAI_AGAIN',
]);

// Expected identities: Android package from the Play listing, iOS bundle id from
// the Xcode project, and the only path that may open the app. A stale file that
// still carries the old package or a "*" scope must fail here.
const ANDROID_PACKAGE = 'com.u3set.mobile';
const IOS_BUNDLE_SUFFIX = '.com.3set.mobile';
const ALLOWED_PATH_PREFIX = '/reset/confirm';

function validateAssetlinks(json) {
  const errors = [];
  const entries = Array.isArray(json) ? json : [];
  if (entries.length === 0) errors.push('assetlinks: no entries at top level');
  const packages = entries.map((e) => e?.target?.package_name).filter(Boolean);
  if (!packages.includes(ANDROID_PACKAGE)) {
    errors.push(
      `assetlinks: package_name must be ${ANDROID_PACKAGE}, got ${JSON.stringify(packages)}`,
    );
  }
  return errors;
}

function validateAasa(json) {
  const errors = [];
  const details = json?.applinks?.details;
  if (!Array.isArray(details) || details.length === 0) {
    errors.push('apple-app-site-association: applinks.details missing');
    return errors;
  }
  const appIds = details.flatMap((d) =>
    Array.isArray(d?.appIDs) ? d.appIDs : d?.appID ? [d.appID] : [],
  );
  if (!appIds.some((id) => typeof id === 'string' && id.endsWith(IOS_BUNDLE_SUFFIX))) {
    errors.push(
      `apple-app-site-association: appIDs must contain <TEAMID>${IOS_BUNDLE_SUFFIX}, got ${JSON.stringify(appIds)}`,
    );
  }
  // Legacy `paths` must never widen back to the whole host.
  const loosePaths = details
    .flatMap((d) => (Array.isArray(d?.paths) ? d.paths : []))
    .filter((p) => typeof p !== 'string' || !p.startsWith(ALLOWED_PATH_PREFIX));
  if (loosePaths.length > 0) {
    errors.push(
      `apple-app-site-association: paths must stay under ${ALLOWED_PATH_PREFIX}, got ${JSON.stringify(loosePaths)}`,
    );
  }
  const components = details.flatMap((d) => (Array.isArray(d?.components) ? d.components : []));
  if (components.length === 0) {
    errors.push(
      `apple-app-site-association: components missing (need a ${ALLOWED_PATH_PREFIX} scope)`,
    );
  } else {
    const looseComponents = components.filter(
      (c) => typeof c?.['/'] !== 'string' || !c['/'].startsWith(ALLOWED_PATH_PREFIX),
    );
    if (looseComponents.length > 0) {
      errors.push(
        `apple-app-site-association: components must stay under ${ALLOWED_PATH_PREFIX}, got ${JSON.stringify(looseComponents.map((c) => c?.['/']))}`,
      );
    }
  }
  return errors;
}

function validate(path, json) {
  if (path.endsWith('assetlinks.json')) return validateAssetlinks(json);
  return validateAasa(json);
}

function inspect(path, res, raw) {
  const errors = [];
  const warnings = [];
  const type = res.headers.get('content-type') ?? '';
  if (res.status >= 300 && res.status < 400) {
    errors.push(`redirect ${res.status} -> ${res.headers.get('location') ?? '(no location)'}`);
  } else if (res.status !== 200) {
    errors.push(`status ${res.status}`);
  }
  if (!type.toLowerCase().startsWith('application/json')) {
    errors.push(`content-type ${type || '(missing)'} (must be application/json)`);
  }
  const placeholder = raw.match(PLACEHOLDER);
  if (placeholder) {
    const message = `placeholder identity still served: ${placeholder[0]}`;
    (allowPlaceholders ? warnings : errors).push(message);
  }
  try {
    errors.push(...validate(path, JSON.parse(raw)));
  } catch {
    errors.push('body is not valid JSON');
  }
  return { errors, warnings, type };
}

async function check(base, path) {
  const url = `${base}${path}`;
  const startedAt = Date.now();
  const deadline = startedAt + timeoutMs;
  let outcome = { errors: ['not checked'], warnings: [], type: '' };
  let retried = false;
  for (;;) {
    const remaining = deadline - Date.now();
    if (remaining <= 0) break;
    // Never let one attempt outlive the overall budget, so a proxy that accepts
    // the connection and never answers cannot stretch this run.
    const attemptTimeout = Math.min(REQUEST_TIMEOUT_MS, Math.max(1000, remaining));
    let retryable = false;
    try {
      const { res, raw } = await fetchFile(url, attemptTimeout);
      outcome = { ...inspect(path, res, raw), status: res.status };
      if (outcome.errors.length === 0) return { url, ...outcome };
      // A container restart briefly yields 502/503 from the proxy; retry those
      // and connection errors, but fail fast on a wrong content type or body.
      retryable = outcome.errors.some((e) => /^status 5\d\d/.test(e));
    } catch (err) {
      const code = errorCode(err);
      // Fall back to the cause for failures undici describes in words only
      // ("bad port"), never to a bare "fetch failed".
      const reason = code ?? err?.cause?.message ?? err?.message ?? String(err);
      outcome = { warnings: [], errors: [`request failed: ${reason}`] };
      retryable = err?.name === 'TimeoutError' || (code !== null && TRANSIENT_NETWORK_ERRORS.has(code));
    }
    const left = deadline - Date.now();
    if (!retryable || left <= 0) break;
    retried = true;
    await wait(Math.min(2000, left));
  }
  // Only meaningful when a retry actually happened; a dead address is reported
  // by its errno alone instead of a misleading "still failing".
  if (retried) outcome.errors.push(`still failing after ${Date.now() - startedAt}ms`);
  return { url, ...outcome };
}

// Mirror lib/balance-alert.ts: comma-separated positive integers only.
function adminTelegramIds(raw) {
  if (!raw) return [];
  return [
    ...new Set(
      raw
        .split(',')
        .map((part) => Number(part.trim()))
        .filter((id) => Number.isSafeInteger(id) && id > 0),
    ),
  ];
}

function loadEnvFiles() {
  const candidates = [
    process.env.APP_LINKS_ENV_FILE,
    '.env',
    '.env.local',
    fileURLToPath(new URL('../.env', import.meta.url)),
    fileURLToPath(new URL('../.env.local', import.meta.url)),
  ].filter(Boolean);
  for (const file of candidates) {
    try {
      // Existing process.env values win over the file, so cron/deploy can
      // override BOT_TOKEN or TELEGRAM_API_ROOT without editing .env.
      process.loadEnvFile(file);
    } catch {
      // Missing or unreadable file: another candidate may still exist.
    }
  }
}

async function notifyAdmins(failed) {
  if (process.env.APP_LINKS_NOTIFY === '0') return;
  loadEnvFiles();
  const token = process.env.BOT_TOKEN?.trim();
  const chatIds = adminTelegramIds(process.env.ADMIN_TELEGRAM_IDS);
  if (!token || chatIds.length === 0) {
    console.warn('APP_LINKS_NOTIFY_SKIP: BOT_TOKEN or ADMIN_TELEGRAM_IDS is not set');
    return;
  }
  const apiRoot = (process.env.TELEGRAM_API_ROOT?.trim() || 'https://api.telegram.org').replace(
    /\/+$/,
    '',
  );
  const text = [
    `🚨 Проверка app-link файлов не прошла (${bases.length} хост):`,
    ...failed.map((r) => `• ${r.url}: ${r.errors.join('; ')}`),
  ]
    .join('\n')
    .slice(0, 4000);

  await Promise.all(
    chatIds.map(async (chatId) => {
      try {
        const res = await fetch(`${apiRoot}/bot${token}/sendMessage`, {
          method: 'POST',
          headers: { 'content-type': 'application/json' },
          body: JSON.stringify({ chat_id: chatId, text, disable_web_page_preview: true }),
          signal: AbortSignal.timeout(NOTIFY_TIMEOUT_MS),
        });
        if (!res.ok) console.warn(`APP_LINKS_NOTIFY_FAIL: chat ${chatId} status ${res.status}`);
        // Proof in the cron log that the alert actually reached the admins.
        else console.log(`APP_LINKS_NOTIFIED chat ${chatId}`);
      } catch (err) {
        console.warn(
          `APP_LINKS_NOTIFY_FAIL: chat ${chatId} ${err?.cause?.code ?? err?.message ?? err}`,
        );
      }
    }),
  );
}

async function main() {
  if (bases.length === 0) {
    console.error(
      `APP_LINKS_FAIL: no app-link hosts found in ${HOST_SOURCES.map((s) => s.file).join(', ')}`,
    );
    process.exitCode = 1;
    return;
  }
  console.log(`APP_LINKS_BASES: ${bases.join(' ')}`);
  const results = [];
  for (const base of bases) {
    for (const file of FILES) results.push(await check(base, file));
  }

  const failed = results.filter((r) => r.errors.length > 0);
  for (const r of results) {
    for (const w of r.warnings) console.warn(`APP_LINKS_WARN: ${r.url}: ${w}`);
    if (r.errors.length === 0) {
      console.log(`APP_LINKS_OK ${r.url} type=${r.type}`);
    } else {
      for (const e of r.errors) console.error(`APP_LINKS_FAIL: ${r.url}: ${e}`);
    }
  }
  if (failed.length > 0) {
    process.exitCode = 1;
    await notifyAdmins(failed);
  }
}

main().catch((err) => {
  console.error(`APP_LINKS_FAIL: ${err?.message ?? err}`);
  process.exitCode = 1;
});
