import type { MetadataRoute } from 'next';
import { env } from '@/lib/env';

// The cabinet is mostly private; crawlers should only index the public
// entry points (auth, partner program, help) and stay out of session,
// admin and API surfaces.
export default function robots(): MetadataRoute.Robots {
  return {
    rules: [
      {
        userAgent: '*',
        allow: '/',
        disallow: [
          '/api/',
          '/admin/',
          '/profile',
          '/keys',
          '/payments',
          '/referrals',
          '/subscription',
          '/pay',
          '/reset',
          '/verify',
        ],
      },
    ],
    host: env.APP_BASE_URL,
  };
}
