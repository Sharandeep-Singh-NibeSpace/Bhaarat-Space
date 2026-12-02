/** @type {import('next').NextConfig} */
// Empty unless a host sets NEXT_PUBLIC_BASE_PATH. Production on the VPS is
// served at http://bharatspace.co and http://www.bharatspace.co, so the
// deploy script leaves this empty.
const basePath = (process.env.NEXT_PUBLIC_BASE_PATH || "").replace(/\/$/, "");

const nextConfig = {
  reactStrictMode: true,
  ...(basePath ? { basePath } : {}),
  async headers() {
    return [
      {
        // Videos and poster images never change once deployed (filenames are
        // stable), so let browsers/CDN cache them for a full year and skip
        // re-validation on repeat visits.
        source: "/videos/:path*",
        headers: [
          {
            key: "Cache-Control",
            value: "public, max-age=31536000, immutable",
          },
        ],
      },
      {
        source: "/images/:path*",
        headers: [
          {
            key: "Cache-Control",
            value: "public, max-age=31536000, immutable",
          },
        ],
      },
    ];
  },
};

module.exports = nextConfig;
