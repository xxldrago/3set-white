// Partner cabinet island for proxy domains ("прокладки"). The partner points
// a domain's A record at our server, picks one of their referral codes, and
// the host worker issues TLS + installs a 301 vhost. This component only
// renders server state and calls the partner-scoped API — no cert logic here.
'use client';

import { useCallback, useEffect, useState } from 'react';

export interface PartnerDomainItem {
  id: string;
  domain: string;
  code: string;
  status: 'pending' | 'active' | 'failed' | 'deleting';
  lastError: string | null;
  createdAt: string;
  activeAt: string | null;
}

export interface AttachableCodeItem {
  code: string;
  label: string;
}

const INPUT =
  'h-10 w-full rounded-lg border border-line bg-transparent px-3 text-sm text-foreground placeholder:text-dim';
const BUTTON =
  'h-10 rounded-lg bg-foreground px-4 text-sm font-semibold text-background transition-opacity disabled:opacity-50';
const QUIET =
  'h-9 rounded-lg border border-line px-3 text-sm text-muted transition-colors hover:text-foreground disabled:opacity-50';

const STATUS: Record<PartnerDomainItem['status'], { text: string; className: string }> = {
  pending: { text: 'Ожидает TLS', className: 'bg-foreground/5 text-muted' },
  active: { text: 'Активен', className: 'bg-lime/20 text-green' },
  failed: { text: 'Ошибка', className: 'bg-red-500/15 text-red-500' },
  deleting: { text: 'Удаляется', className: 'bg-foreground/5 text-muted' },
};

const ERRORS: Record<string, string> = {
  invalid_domain: 'Некорректный домен. Укажите имя вида vpn.example.com.',
  invalid_code: 'Эта реферальная ссылка недоступна для привязки.',
  taken: 'Этот домен уже привязан (возможно, другим партнёром).',
  limit: 'Достигнут лимит доменов (10). Удалите неиспользуемый.',
  bad_request: 'Проверьте домен и ссылку.',
  not_found: 'Запись не найдена.',
  unauthorized: 'Войдите в аккаунт партнёра.',
  internal: 'Ошибка сервера, попробуйте позже.',
};

export default function PartnerDomainsManager({
  domains,
  codes,
  serverIp,
  appUrl,
}: {
  domains: PartnerDomainItem[];
  codes: AttachableCodeItem[];
  serverIp: string | null;
  appUrl: string;
}) {
  const [items, setItems] = useState(domains);
  const [domain, setDomain] = useState('');
  const [code, setCode] = useState(codes[0]?.code ?? '');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [deleting, setDeleting] = useState<string | null>(null);

  const refresh = useCallback(async () => {
    try {
      const res = await fetch('/api/partner/domains', { cache: 'no-store' });
      if (res.ok) {
        const body = (await res.json()) as { domains: PartnerDomainItem[] };
        setItems(body.domains);
      }
    } catch {
      // Keep the last known state — the next poll will retry.
    }
  }, []);

  // Pending/uppercase-status rows change asynchronously on the host worker.
  useEffect(() => {
    if (!items.some((row) => row.status === 'pending' || row.status === 'deleting')) return;
    const timer = setInterval(() => void refresh(), 15_000);
    return () => clearInterval(timer);
  }, [items, refresh]);

  const onCreate = async (event: React.FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    if (busy) return;
    setBusy(true);
    setError(null);
    setNotice(null);
    try {
      const res = await fetch('/api/partner/domains', {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ domain: domain.trim(), code }),
      });
      if (!res.ok) {
        const body = (await res.json().catch(() => ({}))) as { error?: string };
        setError(ERRORS[body.error ?? ''] ?? 'Не удалось привязать домен.');
        setBusy(false);
        return;
      }
      const body = (await res.json()) as { domain: PartnerDomainItem };
      setItems((prev) => [body.domain, ...prev]);
      setDomain('');
      setNotice('Домен добавлен. Сертификат выпускается автоматически — это займёт до 2 минут.');
    } catch {
      setError('Нет связи с сервером');
    }
    setBusy(false);
  };

  const onDelete = async (id: string) => {
    setDeleting(id);
    setError(null);
    try {
      const res = await fetch(`/api/partner/domains?id=${encodeURIComponent(id)}`, {
        method: 'DELETE',
      });
      if (!res.ok) setError('Не удалось удалить домен');
      else await refresh();
    } catch {
      setError('Нет связи с сервером');
    }
    setDeleting(null);
  };

  return (
    <div className="flex flex-col gap-5">
      <div className="rounded-xl border border-line bg-panel p-4 text-sm text-muted">
        <p className="font-semibold text-foreground">Как подключить свой домен</p>
        <ol className="mt-2 list-decimal space-y-1 pl-5">
          <li>
            Укажите A-запись домена на адрес сервера
            {serverIp ? (
              <> <code className="font-mono text-foreground">{serverIp}</code></>
            ) : (
              ' (уточните адрес в поддержке)'
            )}
            . Cloudflare лучше оставить «только DNS» (серый облак) на время выпуска сертификата.
          </li>
          <li>Выберите реферальную ссылку и добавьте домен ниже.</li>
          <li>
            Сертификат Let&apos;s Encrypt и редирект на{' '}
            <code className="font-mono text-foreground">{appUrl}/r/…</code> появятся автоматически,
            обычно в течение двух минут.
          </li>
        </ol>
      </div>

      <form onSubmit={onCreate} className="flex flex-wrap items-end gap-3">
        <label className="flex min-w-72 flex-1 flex-col gap-1 text-sm">
          <span className="text-muted">Ваш домен</span>
          <input
            type="text"
            value={domain}
            onChange={(event) => setDomain(event.target.value)}
            placeholder="vpn.example.com"
            maxLength={253}
            className={INPUT}
          />
        </label>
        <label className="flex min-w-64 flex-col gap-1 text-sm">
          <span className="text-muted">Реферальная ссылка</span>
          <select
            value={code}
            onChange={(event) => setCode(event.target.value)}
            className={INPUT}
          >
            {codes.map((row) => (
              <option key={row.code} value={row.code}>
                {row.label} · {row.code}
              </option>
            ))}
          </select>
        </label>
        <button type="submit" disabled={busy || domain.trim() === '' || code === ''} className={BUTTON}>
          {busy ? 'Добавляем…' : 'Привязать домен'}
        </button>
        {error && <span className="w-full text-sm text-red-500">{error}</span>}
        {notice && <span className="w-full text-sm text-green">{notice}</span>}
      </form>

      {items.length === 0 ? (
        <p className="text-sm text-muted">Доменов пока нет — добавьте первый выше.</p>
      ) : (
        <div className="overflow-x-auto rounded-2xl border border-line">
          <table className="w-full min-w-[44rem] text-left text-sm">
            <thead>
              <tr className="border-b border-line">
                <th scope="col" className="px-3 py-2 font-semibold text-muted">Домен</th>
                <th scope="col" className="px-3 py-2 font-semibold text-muted">Ссылка</th>
                <th scope="col" className="px-3 py-2 font-semibold text-muted">Статус</th>
                <th scope="col" className="px-3 py-2 font-semibold text-muted">
                  <span className="sr-only">Действия</span>
                </th>
              </tr>
            </thead>
            <tbody>
              {items.map((row) => {
                const status = STATUS[row.status] ?? STATUS.pending;
                return (
                  <tr key={row.id} className="border-b border-line last:border-0">
                    <td className="px-3 py-3 align-middle font-mono text-xs text-foreground">
                      <a
                        href={`https://${row.domain}`}
                        target="_blank"
                        rel="noopener noreferrer"
                        className="underline decoration-dotted"
                      >
                        {row.domain}
                      </a>
                      {row.lastError && row.status === 'failed' && (
                        <span className="mt-1 block max-w-xs text-xs text-red-500">
                          {row.lastError}
                        </span>
                      )}
                    </td>
                    <td className="px-3 py-3 align-middle font-mono text-xs text-muted">
                      {row.code}
                    </td>
                    <td className="px-3 py-3 align-middle">
                      <span className={`rounded-full px-2 py-1 text-xs ${status.className}`}>
                        {status.text}
                      </span>
                      {row.status === 'active' && (
                        <code className="mt-1 block break-all text-xs text-muted">
                          {appUrl}/r/{row.code}
                        </code>
                      )}
                    </td>
                    <td className="px-3 py-3 align-middle">
                      <button
                        type="button"
                        onClick={() => void onDelete(row.id)}
                        disabled={deleting === row.id}
                        className={QUIET}
                      >
                        {deleting === row.id ? '…' : 'Удалить'}
                      </button>
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      )}
    </div>
  );
}
