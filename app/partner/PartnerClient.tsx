'use client';

// /partner — client island adapted from the /signup design (auth-page, bg-fx,
// page, brand-panel, form-panel, form-wrap, m-brand, head, card) and adapted
// for partners: referral codes / partner links / partner registration entry.
// Real data: referral summary for partners, active key counter for the brand
// panel. No mock state.
import { useEffect, useRef, useState, type CSSProperties } from 'react';
import Link from 'next/link';
import { t, tp } from '@/lib/i18n';
import type { ReferralSummary } from '@/lib/referrals';

interface PartnerClientProps {
  isPartner: boolean;
  summary: ReferralSummary | null;
  referralLink: string | null;
  legalBaseUrl: string;
  activeKeys: number;
  inviteeDays: number;
}

function ruPlural(n: number, one: string, few: string, many: string): string {
  const m10 = n % 10;
  const m100 = n % 100;
  if (m10 === 1 && m100 !== 11) return one;
  if (m10 >= 2 && m10 <= 4 && (m100 < 12 || m100 > 14)) return few;
  return many;
}

export default function PartnerClient({
  isPartner,
  summary,
  referralLink,
  legalBaseUrl,
  activeKeys,
  inviteeDays,
}: PartnerClientProps) {
  const [copied, setCopied] = useState(false);
  const [keys] = useState(activeKeys);
  const stKeysRef = useRef<HTMLSpanElement | null>(null);

  useEffect(() => {
    const countUp = (el: HTMLElement, to: number, dur: number, suffix = '') => {
      const st = performance.now();
      const from = parseInt(el.textContent ?? '0', 10) || 0;
      const step = (now: number) => {
        const p = Math.min(1, (now - st) / dur);
        const e = 1 - Math.pow(1 - p, 3);
        el.textContent = String(Math.round(from + (to - from) * e)) + suffix;
        if (p < 1) requestAnimationFrame(step);
      };
      requestAnimationFrame(step);
    };
    const st = setTimeout(() => {
      const k = stKeysRef.current;
      if (k) {
        if (activeKeys >= 100) countUp(k, activeKeys, 1400);
        else k.textContent = String(activeKeys);
      }
    }, 350);
    return () => clearTimeout(st);
  }, [activeKeys]);

  // Reveal animations (same contract as /login + /signup): `.reveal` starts
  // at opacity 0 and only becomes visible via the `in` class.
  useEffect(() => {
    const io = new IntersectionObserver(
      (ents) => {
        ents.forEach((en) => {
          if (en.isIntersecting) {
            (en.target as HTMLElement).classList.add('in');
            io.unobserve(en.target);
          }
        });
      },
      { threshold: 0.1 },
    );
    document.querySelectorAll('.reveal').forEach((el) => io.observe(el));
    return () => io.disconnect();
  }, []);

  const copyReferralLink = async () => {
    if (!referralLink) return;
    try {
      await navigator.clipboard.writeText(referralLink);
      setCopied(true);
      window.setTimeout(() => setCopied(false), 2000);
    } catch {
      // Clipboard may be unavailable; the user can copy from the input.
    }
  };

  const headTitle = isPartner && summary ? t('admin.partnerTitle') : 'Стань партнёром';
  const headText =
    isPartner && summary
      ? t('admin.partnerSubtitle')
      : t('home.refText', {
          m: inviteeDays,
          friendDays: tp('home.refDay', inviteeDays),
        });

  return (
    <div className="auth-page">
      <div className="bg-fx">
        <div className="grid" aria-hidden="true" />
        <div className="blob b1" aria-hidden="true" />
        <div className="blob b2" aria-hidden="true" />
        <div className="blob b3" aria-hidden="true" />
      </div>

      <div className="page">
        {/* LEFT brand panel */}
        <section className="brand-panel">
          <div className="orbits" aria-hidden="true">
            <div className="ring"><span className="dotp" /></div>
            <div className="ring r2"><span className="dotp" style={{ background: 'var(--cyan)', boxShadow: '0 0 12px rgba(99,215,200,.9)' }} /></div>
            <div className="ring r3"><span className="dotp" /></div>
          </div>
          <a className="brand reveal" href={legalBaseUrl} style={{ '--d': '0ms' } as CSSProperties}>
            <svg className="mark" viewBox="0 0 32 32" fill="none" aria-hidden="true">
              <path d="M16 3l10 4.5V15c0 7-4.5 11-10 13C10.5 26 6 22 6 15V7.5L16 3z" fill="#1b2a1c" />
              <path d="M11 16l3.5 3.5L21 13" stroke="#b7ff45" strokeWidth="2.4" strokeLinecap="round" strokeLinejoin="round" />
            </svg>
            <span>3<em>set</em><span className="dom mono">.online</span></span>
          </a>
          <div className="bp-title reveal" style={{ '--d': '80ms' } as CSSProperties}>
            <h1>VPN который <em>работает</em> везде.</h1>
            <p>Один ключ — все ваши устройства. WireGuard-подключение, безлимитный трафик и личный кабинет, где всё под контролем.</p>
          </div>
          <div className="feats reveal" style={{ '--d': '160ms' } as CSSProperties}>
            <div className="feat">
              <span className="fic">
                <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
                  <path d="M12 2 3 7v6c0 5 3.8 8.6 9 10 5.2-1.4 9-5 9-10V7z" />
                  <path d="m9 12 2 2 4-4" />
                </svg>
              </span>
              <div>
                <b>Без логов трафика</b>
                <span>В кабинете виден только срок ключа, трафик и число устройств</span>
              </div>
            </div>
            <div className="feat">
              <span className="fic">
                <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
                  <path d="m13 2-9 12h7l-1 8 9-12h-7z" />
                </svg>
              </span>
              <div>
                <b>WireGuard и VLESS</b>
                <span>Сервер подбирается автоматически — или вручную в клиенте</span>
              </div>
            </div>
            <div className="feat">
              <span className="fic">
                <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
                  <rect width="14" height="20" x="5" y="2" rx="2" />
                  <path d="M12 18h.01" />
                </svg>
              </span>
              <div>
                <b>Все устройства на одном ключе</b>
                <span>Телефон, ноутбук, планшет и Smart TV — одна ссылка подписки</span>
              </div>
            </div>
          </div>
          <div className="bp-stats reveal" style={{ '--d': '240ms' } as CSSProperties}>
            <div className="bs">
              <b>∞</b>
              <span>любое количество пользователей</span>
            </div>
            <div className="bs">
              <b ref={stKeysRef}>{keys}</b>
              <span>{ruPlural(keys, 'активный ключ', 'активных ключа', 'активных ключей')}</span>
            </div>
            <div className="bs">
              <b>WG</b>
              <span>WireGuard · VLESS</span>
            </div>
          </div>
        </section>

        {/* RIGHT form panel */}
        <section className="form-panel">
          <div className="form-wrap">
            <div className="m-brand">
              <a className="brand" href={legalBaseUrl}>
                <svg className="mark" viewBox="0 0 32 32" fill="none" style={{ width: 34, height: 34 }}>
                  <path d="M16 3l10 4.5V15c0 7-4.5 11-10 13C10.5 26 6 22 6 15V7.5L16 3z" fill="#1b2a1c" />
                  <path d="M11 16l3.5 3.5L21 13" stroke="#b7ff45" strokeWidth="2.4" strokeLinecap="round" strokeLinejoin="round" />
                </svg>
                <span>3<em>set</em><span className="dom mono">.online</span></span>
              </a>
              <span className="mono dim" style={{ fontSize: 11 }}>WireGuard · VLESS</span>
            </div>

            <header className="head reveal" style={{ '--d': '80ms' } as CSSProperties}>
              <h2>{headTitle}</h2>
              <p>{headText}</p>
            </header>

            <div className="card reveal" style={{ '--d': '160ms' } as CSSProperties}>
              {isPartner && summary && referralLink ? (
                <div style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
                  <div className="field">
                    <label>{t('auth.refYourLink')}</label>
                    <div className="inp-wrap">
                      <svg className="lic" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
                        <path d="M10 13a5 5 0 0 0 7.5.5l3-3a5 5 0 0 0-7-7l-1.7 1.7" />
                        <path d="M14 11a5 5 0 0 0-7.5-.5l-3 3a5 5 0 0 0 7 7l1.7-1.7" />
                      </svg>
                      <input className="input" value={referralLink} readOnly aria-readonly style={{ paddingRight: 16 }} />
                    </div>
                  </div>
                  <button type="button" className="btn btn-primary block" onClick={() => void copyReferralLink()}>
                    {copied ? t('auth.refCopied') : t('auth.refCopy')}
                  </button>
                  <div>
                    <Link href="/admin/partner/promos" className="btn btn-ghost block sm">
                      {t('admin.partnerPromoTitle')}
                    </Link>
                  </div>
                </div>
              ) : (
                <div style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
                  <ol className="steps">
                    <li>
                      <span className="n">1</span>
                      {t('home.refStep1')}
                    </li>
                    <li>
                      <span className="n">2</span>
                      {t('home.refStep2')}
                    </li>
                    <li>
                      <span className="n">3</span>
                      {t('home.refStep3')}
                    </li>
                  </ol>
                  <Link href="/login" className="btn btn-primary block">
                    {t('auth.loginViaBot')}
                  </Link>
                  <Link href="/login?mode=register" className="btn btn-ghost block">
                    {t('auth.registerCta')}
                  </Link>
                </div>
              )}
            </div>
          </div>
        </section>
      </div>
    </div>
  );
}
