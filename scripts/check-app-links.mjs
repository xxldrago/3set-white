// App-link association smoke check: both well-known files must be reachable as
// JSON and must not still carry a placeholder identity. Apple and Google fetch
// these exact URLs, so a proxy rule that adds a redirect, rewrites the type or
// serves a stale file breaks verification silently otherwise.
//
// Usage:
//   node scripts/check-app-links.mjs                       # prod base by default
//   node scripts/check-app-links.mjs http://127.0.0.1:3001
//   APP_LINKS_BASE_URL=https://dash.3set.online APP_LINKS_TIMEOUT_MS=90000 \
//     node scripts/check-app-links.mjs
const DEFAULT_BASE = 'https://dash.3set.online';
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

const base = (process.argv[2] || process.env.APP_LINKS_BASE_URL || DEFAULT_BASE).replace(/\/+$/, '');
const timeoutMs = Number(process.env.APP_LINKS_TIMEOUT_MS ?? 60000);

function wait(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

async function fetchFile(url) {
  // Manual redirects: Apple rejects a redirect here, so it must fail the check
  // instead of being followed to a happy 200.
  const res = await fetch(url, { redirect: 'manual' });
  return { res, raw: await res.text() };
}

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

async function check(path) {
  const url = `${base}${path}`;
  const deadline = Date.now() + timeoutMs;
  let outcome = { errors: ['not checked'], warnings: [], type: '' };
  for (;;) {
    try {
      const { res, raw } = await fetchFile(url);
      outcome = { ...inspect(path, res, raw), status: res.status };
      // A container restart briefly yields 502/503 from the proxy; retry those
      // and connection errors, but fail fast on a wrong content type or body.
      const transient = outcome.errors.some((e) => /^status 5\d\d/.test(e));
      if (outcome.errors.length === 0 || !transient) break;
    } catch (err) {
      outcome = {
        warnings: [],
        errors: [`request failed: ${err?.cause?.code ?? err?.message ?? err}`],
      };
    }
    if (Date.now() > deadline) {
      outcome.errors.push(`still failing after ${timeoutMs}ms`);
      break;
    }
    await wait(2000);
  }
  return { url, ...outcome };
}

async function main() {
  const results = [];
  for (const file of FILES) results.push(await check(file));

  const failed = results.filter((r) => r.errors.length > 0);
  for (const r of results) {
    for (const w of r.warnings) console.warn(`APP_LINKS_WARN: ${r.url}: ${w}`);
    if (r.errors.length === 0) {
      console.log(`APP_LINKS_OK ${r.url} type=${r.type}`);
    } else {
      for (const e of r.errors) console.error(`APP_LINKS_FAIL: ${r.url}: ${e}`);
    }
  }
  if (failed.length > 0) process.exitCode = 1;
}

main().catch((err) => {
  console.error(`APP_LINKS_FAIL: ${err?.message ?? err}`);
  process.exitCode = 1;
});
