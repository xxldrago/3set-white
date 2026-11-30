// Fixed bar shown only while an administrator is signed in as another user.
// The flag comes from a server endpoint (the impersonation token is httpOnly),
// so a normal visitor gets no extra DOM and no client-side secret handling.
'use client';

import { useCallback, useEffect, useState } from 'react';

export default function ImpersonationBar() {
  const [active, setActive] = useState(false);
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    const controller = new AbortController();
    void fetch('/api/admin/impersonate', { signal: controller.signal, cache: 'no-store' })
      .then((res) => (res.ok ? res.json() : null))
      .then((body: { active?: boolean } | null) => {
        if (body?.active === true) setActive(true);
      })
      .catch(() => undefined);
    return () => controller.abort();
  }, []);

  const stop = useCallback(async () => {
    if (busy) return;
    setBusy(true);
    try {
      const res = await fetch('/api/admin/impersonate', { method: 'POST' });
      // Full document navigation (not router.push) discards cached admin RSC
      // state; replace so Back cannot return to the impersonated session view.
      if (res.ok) window.location.replace('/admin');
      else setBusy(false);
    } catch {
      setBusy(false);
    }
  }, [busy]);

  if (!active) return null;
  return (
    <div
      role="status"
      className="fixed inset-x-0 bottom-0 z-[100] flex items-center justify-center gap-3 border-t border-[#f5c451]/40 bg-[#1a1505] px-4 py-2 text-sm text-[#f5c451]"
    >
      <span>Вы вошли в кабинет под другим пользователем</span>
      <button
        type="button"
        onClick={() => void stop()}
        disabled={busy}
        className="rounded-lg border border-[#f5c451]/50 px-3 py-1 font-semibold transition-opacity disabled:opacity-50"
      >
        {busy ? '…' : 'Вернуться в админку'}
      </button>
    </div>
  );
}
