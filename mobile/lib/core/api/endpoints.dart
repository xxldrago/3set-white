/// API endpoint paths for the mobile client.
/// All paths are relative to the base URL (https://dash.3set.online).
class Endpoints {
  // Auth endpoints
  static const String authLogin = '/api/mobile/auth/login';
  static const String authRegister = '/api/mobile/auth/register';
  static const String authRefresh = '/api/mobile/auth/refresh';
  static const String telegramNonce = '/api/mobile/auth/telegram/nonce';
  static const String telegramPoll = '/api/mobile/auth/telegram/poll';

  // Password reset (public, signed-out): request a mailed link, then redeem
  // its one-time token with a new password.
  static const String passwordResetRequest = '/api/auth/email/password/request';
  static const String passwordResetConfirm = '/api/auth/email/password/confirm';

  // Subscription & Shop endpoints (Phase 21). All prices, promo percentages
  // and payment URLs come from our BFF; the client never calls ARTEMIDA.
  static const String subscription = '/api/mobile/subscription';
  static const String pricing = '/api/mobile/pricing';
  static const String promoApply = '/api/mobile/promo/apply';

  // Future endpoints (Phase 19+)
  static const String servers = '/api/mobile/servers';

  /// Thin tunnel RTT echo (Phase 23): the client times this request through
  /// the live tun. It is deliberately public and carries no identity.
  static const String rttEcho = '/api/mobile/rtt/echo';

  /// Backend-built full TUN config (D-01): client sends only `serverId` and
  /// never assembles a config or talks to ARTEMIDA directly.
  static const String config = '/api/mobile/config';
  static const String keys = '/api/mobile/keys';
  static const String payments = '/api/mobile/payments';
  static const String devices = '/api/mobile/devices';

  /// Opaque device token path segment, URL-encoded (T-22-02). The client never
  /// sends a keyId; ownership is derived server-side from the JWT.
  static String device(String token) => '$devices/${Uri.encodeComponent(token)}';

  // Payment flow (Phase 21, D-04/D-05/D-06): create returns our non-secret
  // order id plus the server-returned hosted payment URL; status is a DB-only
  // ownership-scoped poll. No amount is ever sent by the client.
  static const String paymentCreate = '/api/mobile/payments/create';
  static const String paymentStatusPrefix = '/api/mobile/payments/status/';
  static String paymentStatus(String orderId) =>
      '$paymentStatusPrefix${Uri.encodeComponent(orderId)}';
}
