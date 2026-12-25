import tailwindcss from '@tailwindcss/vite';
import react from '@vitejs/plugin-react';
import fs from 'fs';
import path from 'path';
import { defineConfig } from 'vite';

const pkg = JSON.parse(
  fs.readFileSync(path.resolve(import.meta.dirname, 'package.json'), 'utf-8')
) as { version: string };
const appVersion = String(pkg.version || '0.0.0-dev').replace(/^v/i, '').trim() || '0.0.0-dev';

const sharedAssetsDir = path.resolve(import.meta.dirname, '../assets');
const assetMimeTypes: Record<string, string> = {
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.webp': 'image/webp',
  '.svg': 'image/svg+xml',
  '.ico': 'image/x-icon',
};

export default defineConfig({
  define: {
    __APP_VERSION__: JSON.stringify(appVersion),
  },
  plugins: [
    react(),
    tailwindcss(),
    {
      name: 'shared-assets-and-proxies',
      configureServer(server) {
        server.middlewares.use('/assets', (req, res, next) => {
          const rawUrl = (req.url || '/').split('?')[0];
          const cleanName = path.basename(decodeURIComponent(rawUrl));
          if (!cleanName || cleanName === '.' || cleanName === '..') {
            next();
            return;
          }
          const filePath = path.join(sharedAssetsDir, cleanName);
          if (!fs.existsSync(filePath) || !fs.statSync(filePath).isFile()) {
            next();
            return;
          }
          const ext = path.extname(filePath).toLowerCase();
          res.statusCode = 200;
          res.setHeader('Content-Type', assetMimeTypes[ext] || 'application/octet-stream');
          res.setHeader('Cache-Control', 'public, max-age=300');
          fs.createReadStream(filePath).pipe(res);
        });

        server.middlewares.use('/api/barbel-mods-manifest', async (_req, res) => {
          try {
            const r = await fetch(
              'https://github.com/barbeldsgn/xxxOTS-Client-unofficial/releases/latest/download/mods-manifest.json',
              {
                headers: {
                  'User-Agent': `Mozilla/5.0 XXXOTS-Launcher/${appVersion}`,
                  'Cache-Control': 'no-cache',
                  Pragma: 'no-cache',
                },
                signal: AbortSignal.timeout(6000),
              }
            );
            if (r.ok) {
              const body = await r.text();
              res.statusCode = 200;
              res.setHeader('Content-Type', 'application/json; charset=utf-8');
              res.setHeader('Cache-Control', 'no-store');
              res.end(body);
              return;
            }
          } catch {
            // fallback handled by client preview
          }
          res.statusCode = 502;
          res.setHeader('Content-Type', 'application/json; charset=utf-8');
          res.end(JSON.stringify({ error: 'manifest_unavailable' }));
        });

        server.middlewares.use('/api/changelog', async (req, res) => {
          const MAX_BYTES = 512 * 1024;
          const parsedUrl = new URL(req.url || '/', 'http://localhost');
          const source = parsedUrl.searchParams.get('source');
          const ALLOWED_URLS: Record<string, string> = {
            launcher:
              'https://raw.githubusercontent.com/barbeldsgn/xxxOTS-Launcher-unofficial/main/CHANGELOG.md',
            barbelMods:
              'https://raw.githubusercontent.com/barbeldsgn/xxxOTS-Client-unofficial/main/CHANGELOG.md',
          };
          const targetUrl = source ? ALLOWED_URLS[source] : undefined;
          if (!targetUrl) {
            res.statusCode = 400;
            res.setHeader('Content-Type', 'text/plain; charset=utf-8');
            res.end('Nieznane źródło listy zmian.');
            return;
          }

          try {
            const r = await fetch(targetUrl, {
              headers: {
                'User-Agent': `Mozilla/5.0 XXXOTS-Launcher/${appVersion}`,
                'Cache-Control': 'no-cache',
                Pragma: 'no-cache',
              },
              signal: AbortSignal.timeout(8000),
            });
            if (r.ok) {
              const body = await r.text();
              if (Buffer.byteLength(body, 'utf8') > MAX_BYTES) {
                res.statusCode = 413;
                res.setHeader('Content-Type', 'text/plain; charset=utf-8');
                res.end('Plik listy zmian przekracza dozwolony limit rozmiaru.');
                return;
              }
              res.statusCode = 200;
              res.setHeader('Content-Type', 'text/markdown; charset=utf-8');
              res.setHeader('Cache-Control', 'no-store');
              res.end(body);
              return;
            }
          } catch {
            // Fallback do lokalnego pliku CHANGELOG.md w trybie dev
          }

          if (source === 'launcher') {
            const localChangelogPath = path.resolve(import.meta.dirname, '../CHANGELOG.md');
            if (fs.existsSync(localChangelogPath)) {
              const localBody = fs.readFileSync(localChangelogPath, 'utf-8');
              if (Buffer.byteLength(localBody, 'utf8') <= MAX_BYTES) {
                res.statusCode = 200;
                res.setHeader('Content-Type', 'text/markdown; charset=utf-8');
                res.setHeader('Cache-Control', 'no-store');
                res.end(localBody);
                return;
              }
            }
          }

          res.statusCode = 502;
          res.setHeader('Content-Type', 'text/plain; charset=utf-8');
          res.end('Nie udało się pobrać listy zmian z GitHuba.');
        });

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
                  'User-Agent': `Mozilla/5.0 XXXOTS-Launcher/${appVersion}`,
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
    {
      name: 'copy-shared-assets-to-dist',
      apply: 'build',
      closeBundle(error?: Error): void {
        if (error) return;
        const distDir = path.resolve(import.meta.dirname, 'dist');
        const distAssets = path.resolve(distDir, 'assets');
        if (fs.existsSync(distDir) && fs.existsSync(sharedAssetsDir)) {
          fs.cpSync(sharedAssetsDir, distAssets, { recursive: true, force: true });
        }
      },
    },
  ],
  clearScreen: false,
  resolve: {
    dedupe: ['react', 'react-dom'],
    alias: {
      '@': path.resolve(import.meta.dirname, '.'),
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
