'use client';

import { useEffect } from 'react';

// Metrika counter for the white-label site. The cabinet has no counter of its
// own, so this page loads it on demand and fires the `purchase` goal once per
// browser session after a successful payment.
const COUNTER_ID = 114976901;

type YmFn = ((...args: unknown[]) => void) & { a?: unknown[][]; l?: number };

export default function PaySuccessGoal() {
  useEffect(() => {
    const key = '3set_purchase_goal';
    if (sessionStorage.getItem(key)) return;
    sessionStorage.setItem(key, '1');

    const w = window as unknown as { ym?: YmFn };
    if (!w.ym) {
      const queue = ((...args: unknown[]) => {
        queue.a!.push(args);
      }) as YmFn;
      queue.a = [];
      queue.l = Date.now();
      w.ym = queue;
    }
    if (!document.querySelector('script[src*="mc.yandex.ru/metrika/tag.js"]')) {
      const s = document.createElement('script');
      s.async = true;
      s.src = 'https://mc.yandex.ru/metrika/tag.js';
      document.head.appendChild(s);
    }
    w.ym(COUNTER_ID, 'init', { ssr: true, webvisor: false, clickmap: false });
    w.ym(COUNTER_ID, 'reachGoal', 'purchase');
  }, []);

  return null;
}
