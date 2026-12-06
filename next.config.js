/** @type {import('next').NextConfig} */
const nextConfig = {
  output: 'export',
  // Export each route as <route>/index.html for static hosting.
  trailingSlash: true,
  images: {
    unoptimized: true,
  },
};

module.exports = nextConfig;
