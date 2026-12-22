import tailwindcss from '@tailwindcss/vite';
import react from '@vitejs/plugin-react';
import path from 'path';
import { defineConfig } from 'vite';

export default defineConfig({
  plugins: [
    react(),
    tailwindcss(),
    {
      name: 'online-status-proxy',
      configureServer(server) {
        server.middlewares.use('/api/online-status', async (_req, res) => {
          const parseHtmlCount = (html: string): number | null => {
            const m = html.match(/players-count["'][^>]*>\s*(\d{1,5})\s*</i);
            if (m) return Number(m[1]);
            if (/is-offline|server offline|serwer offline/i.test(html)) return 0;
            return null;
          };
          const fetchText = async (url: string): Promise<string | null> => {
            try {
              const r = await fetch(url, {
                headers: {
                  'User-Agent': 'Mozilla/5.0 XXXOTS-Launcher/1.1',
                  'Cache-Control': 'no-cache',
                  Pragma: 'no-cache',
                },
                signal: AbortSignal.timeout(4000),
              });
              return r.ok ? await r.text() : null;
            } catch {
              return null;
            }
          };

          let longCount: number | null = null;
          let ultraCount: number | null = null;
          const ts = Date.now();
          const rawJson = await fetchText(`https://xxxots.pl/landing-status.php?_t=${ts}`);
          if (rawJson) {
            try {
              const parsed = JSON.parse(rawJson);
              if (parsed?.xxx && typeof parsed.xxx === 'object') {
                longCount = parsed.xxx.online ? Number(parsed.xxx.players ?? 0) : 0;
              }
              if (parsed?.ultra && typeof parsed.ultra === 'object') {
                ultraCount = parsed.ultra.online ? Number(parsed.ultra.players ?? 0) : 0;
              }
            } catch {
              // fall through to HTML fallback
            }
          }
          if (longCount === null) {
            const html = await fetchText(`https://xxxots.pl/online?_t=${ts}`);
            if (html) longCount = parseHtmlCount(html);
          }
          if (ultraCount === null) {
            const html = await fetchText(`https://ultra.xxxots.pl/online?_t=${ts}`);
            if (html) ultraCount = parseHtmlCount(html);
          }

          res.statusCode = 200;
          res.setHeader('Content-Type', 'application/json; charset=utf-8');
          res.setHeader('Cache-Control', 'no-store');
          res.end(JSON.stringify({ long: longCount, ultra: ultraCount }));
        });
      },
    },
  ],
  clearScreen: false,
  resolve: {
    dedupe: ['react', 'react-dom'],
    alias: {
      '@': path.resolve(__dirname, '.'),
    },
  },
  server: {
    port: 3000,
    strictPort: true,
    host: '0.0.0.0',
  },
  build: {
    outDir: 'dist',
    emptyOutDir: true,
  },
});
