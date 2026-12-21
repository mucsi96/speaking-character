import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';

// In production the built client is a static nginx image (client/Dockerfile)
// served from the root path; the Gateway routes /api to the Node server on the
// same host. Locally, `vite` (dev) and `vite preview` (built client; it reuses
// `server.proxy`) proxy /api to the Express server, like the Gateway does.
export default defineConfig({
  base: '/',
  plugins: [react()],
  server: {
    host: true,
    port: 5173,
    proxy: {
      '/api': {
        target: 'http://localhost:3000',
        changeOrigin: true,
      },
    },
  },
  build: {
    outDir: 'dist',
    sourcemap: false,
  },
});
