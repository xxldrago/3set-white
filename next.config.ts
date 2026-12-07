import type { NextConfig } from "next";

const nextConfig: NextConfig = {
  output: "standalone",
  experimental: {
    optimizePackageImports: ['lucide-react'],
    staleTimes: {
      dynamic: 30,
      static: 180,
    },
  },
  outputFileTracingIncludes: {
    "/api/tickets/**": ["node_modules/sharp/**/*", "node_modules/@img/**/*"],
    "/**": ["generated/prisma/**/*"],
  },
  async headers() {
    return [
      {
        // Apple fetches the association file itself and expects JSON; Next serves
        // extension-less public files as application/octet-stream.
        source: "/.well-known/apple-app-site-association",
        headers: [{ key: "Content-Type", value: "application/json" }],
      },
    ];
  },
};

export default nextConfig;
