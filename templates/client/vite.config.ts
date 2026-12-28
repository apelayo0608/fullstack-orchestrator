import tailwindcss from '@tailwindcss/vite';
import react from '@vitejs/plugin-react';
import { fileURLToPath, URL } from 'node:url';
import { defineConfig } from 'vite';
import { devCsp, productionCsp, spaHeaders } from './csp';

export default defineConfig({
  plugins: [react(), tailwindcss()],
  resolve: {
    alias: { '@': fileURLToPath(new URL('./src', import.meta.url)) },
  },
  server: {
    port: 5173,
    strictPort: true,
    // CSP on by default (csp.ts). Dev allows only what Vite's HMR needs; preview is the production policy.
    headers: spaHeaders(devCsp),
    proxy: {
      // The browser only ever talks to :5173. Cookies stay first-party, no CORS in dev,
      // and the client uses relative /api URLs that also work behind the prod reverse proxy.
      '/api': {
        target: process.env.API_ORIGIN ?? 'http://localhost:4000',
        changeOrigin: true,
      },
    },
  },
  preview: {
    port: 4173,
    strictPort: true,
    headers: spaHeaders(productionCsp),
    proxy: {
      '/api': { target: process.env.API_ORIGIN ?? 'http://localhost:4000', changeOrigin: true },
    },
  },
});
