// Serves the frontend static export the way CloudFront serves it in production.
//
// `next dev` cannot serve /search/<id>/: search ids are created at runtime, so
// there is no route to match and the results map is unreachable locally. In
// production CloudFront rewrites /search/* to /search/index.html. This server
// mirrors that, so the results page and its map can be validated locally.
//
//   /api/*   -> backend            (CloudFront "backend-lambda" behavior)
//   /tiles/* -> data build output  (CloudFront "data-artifacts" behavior)
//   else     -> frontend export    (CloudFront "frontend-static" behavior)
//
// Usage:
//   cd services/frontend && npm run build
//   node scripts/serve-static.mjs
//
// Env: PORT (default 3000), BACKEND_PORT (default 8000)
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import zlib from 'node:zlib';
import { fileURLToPath } from 'node:url';

const REPO_ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const STATIC_ROOT = path.join(REPO_ROOT, 'services/frontend/out');
const TILES_ROOT = path.join(REPO_ROOT, 'services/data/build/tiles');
const PORT = Number(process.env.PORT || 3000);
const BACKEND_PORT = Number(process.env.BACKEND_PORT || 8000);
const BACKEND_HOST = '127.0.0.1';

const CONTENT_TYPES = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.json': 'application/json',
  '.svg': 'image/svg+xml',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.webp': 'image/webp',
  '.ico': 'image/x-icon',
  '.woff': 'font/woff',
  '.woff2': 'font/woff2',
  '.txt': 'text/plain; charset=utf-8',
  '.pbf': 'application/x-protobuf',
};

// Mirrors aws_cloudfront_function.viewer_request in infra/aws/terraform/main.tf.
function rewriteUri(uri) {
  if (uri.startsWith('/search/')) return '/search/index.html';
  if (uri === '/') return '/index.html';
  if (uri.endsWith('/')) return `${uri}index.html`;
  if (!path.basename(uri).includes('.')) return `${uri}/index.html`;
  return uri;
}

function send(res, status, body, headers = {}) {
  res.writeHead(status, headers);
  res.end(body);
}

function serveApi(req, res) {
  const upstream = http.request(
    {
      host: BACKEND_HOST,
      port: BACKEND_PORT,
      path: req.url,
      method: req.method,
      headers: { ...req.headers, host: `${BACKEND_HOST}:${BACKEND_PORT}` },
    },
    (backendRes) => {
      res.writeHead(backendRes.statusCode || 502, backendRes.headers);
      backendRes.pipe(res);
    },
  );
  upstream.on('error', (error) =>
    send(res, 502, `Backend unreachable on port ${BACKEND_PORT}: ${error.message}`, {
      'content-type': 'text/plain',
    }),
  );
  req.pipe(upstream);
}

// Production stores tiles gzipped in S3 and CloudFront passes the encoding
// through, so gzip here too and send the same headers publish_data.sh sets.
function serveTile(res, uri) {
  const tilePath = path.join(TILES_ROOT, uri.slice('/tiles/'.length));
  if (!tilePath.startsWith(TILES_ROOT)) return send(res, 403, 'Forbidden');

  return fs.readFile(tilePath, (err, data) => {
    if (err) return send(res, 404, 'Tile not found', { 'content-type': 'text/plain' });
    zlib.gzip(data, (gzipErr, gzipped) => {
      if (gzipErr) return send(res, 500, 'Failed to gzip tile');
      send(res, 200, gzipped, {
        'content-type': 'application/x-protobuf',
        'content-encoding': 'gzip',
        'cache-control': 'public, max-age=2592000',
      });
    });
  });
}

function serveStatic(res, uri) {
  const filePath = path.join(STATIC_ROOT, rewriteUri(uri));
  if (!filePath.startsWith(STATIC_ROOT)) return send(res, 403, 'Forbidden');

  return fs.readFile(filePath, (err, data) => {
    if (err) return send(res, 404, 'Not found', { 'content-type': 'text/plain' });
    send(res, 200, data, {
      'content-type': CONTENT_TYPES[path.extname(filePath)] || 'application/octet-stream',
    });
  });
}

if (!fs.existsSync(path.join(STATIC_ROOT, 'index.html'))) {
  console.error(`Missing frontend export: ${STATIC_ROOT}`);
  console.error('Run "npm run build" in services/frontend first.');
  process.exit(1);
}

if (!fs.existsSync(TILES_ROOT)) {
  console.error(`Missing vector tiles directory: ${TILES_ROOT}`);
  console.error('Run ./scripts/build_data.sh first.');
  process.exit(1);
}

http
  .createServer((req, res) => {
    const uri = decodeURIComponent(new URL(req.url, 'http://localhost').pathname);
    if (uri.startsWith('/api/')) return serveApi(req, res);
    if (uri.startsWith('/tiles/')) return serveTile(res, uri);
    return serveStatic(res, uri);
  })
  .listen(PORT, () => {
    console.log(`Serving the static export on http://localhost:${PORT}`);
    console.log(`  static : ${STATIC_ROOT}`);
    console.log(`  tiles  : ${TILES_ROOT}`);
    console.log(`  api    : proxied to http://${BACKEND_HOST}:${BACKEND_PORT}`);
  });
