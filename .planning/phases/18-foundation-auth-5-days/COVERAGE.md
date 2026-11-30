# API Coverage — Telegram Bot API (Phase 18: Foundation & Auth)

> Full coverage by default. Opt-outs are explicit, reasoned decisions.
> Phase 18 integrates one external surface: the Telegram Bot API, driven by Telegraf in
> `lib/bot.ts` and reached only from the server (`POST /api/telegram/webhook`). The
> `/api/mobile/*` REST routes are first-party Next.js code and are therefore not an
> external-API surface in this matrix.
> The mobile client never talks to Telegram or to any other third party: it calls the
> first-party backend and opens `t.me/<bot>?start=nonce_<32 hex>` via `url_launcher`.

## Capability matrix — Telegram Bot API

| capability | decision | reason |
|---|---|---|
| Update delivery (`POST /api/telegram/webhook`) | INTEGRATE | Single ingress for every bot update; secret-token checked by the webhook route before the Telegraf handler runs. |
| `sendMessage` replies | INTEGRATE | `/start` acknowledgements (`bot.mobileLoginDone`, `bot.loginCode`, `bot.loginInvalid`, `bot.welcome`) are the only user-visible confirmation of a bind. |
| `/start` payload parsing (`nonce_`, `login_`, `link_`, `payment_*`) | INTEGRATE | The `nonce_` branch is the Phase 18 deep-link handshake: `parseNonceStartPayload` → `bindMobileNonce` stamps `telegram_id`, which flips `telegram/poll` from 202 to 200. |
| `answerCallbackQuery` | INTEGRATE | Every inline-keyboard panel acknowledges its callback, so the client spinner clears instead of hanging. |
| `editMessageText` (panel navigation) | INTEGRATE | «В меню» and the panel screens edit one message in place rather than stacking new ones. |
| Telegram Login Widget / WebApp `initData` verification | OPT-OUT | Phase 18 auth is email+password plus the nonce deep link; no widget or Mini App surface exists, so there is no `initData` to verify. |
| Telegram Payments (`sendInvoice` / `pre_checkout_query`) | OPT-OUT | Checkout runs through the Platega hosted page and the shared webhook (Phase 21); the bot only receives the `payment_success_*` return link. |
| `setMyCommands` / bot command catalog | OPT-OUT | Not needed for authentication; the bot is menu/keyboard driven and Phase 18 adds no command catalog. |
| `getFile` / user photos / documents | OPT-OUT | No file or avatar capability is used by any auth flow. |
| Chat administration (ban / restrict / member management) | OPT-OUT | Out of scope for a VPN sales bot and for Phase 18 auth. |

## Notes

- `REQ-AUTH-03` is the only Phase 18 requirement that touches the external surface; it is
  satisfied by the nonce-only handshake (SEED-001): the nonce row is created with
  `user_id = null`, so a leaked nonce can only authenticate the Telegram account that
  presses Start, never attach to an existing cabinet account.
- Rate limiting, retries and message text live server-side; no bot token, update payload
  or raw Telegram error text is returned to the mobile client or written to logs.
