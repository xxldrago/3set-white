import type { MetadataRoute } from 'next';

// The cabinet is private: nothing on dash.3set.online should be indexed.
// robots.txt alone cannot remove already-indexed URLs, so pages also send
// noindex (see the root layout metadata and the X-Robots-Tag header).
export default function robots(): MetadataRoute.Robots {
  return {
    rules: [
      {
        userAgent: '*',
        disallow: '/',
      },
    ],
  };
}
