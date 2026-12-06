'use strict';

// notify-svc: a tiny HTTP service with no runtime dependencies.
// Every request writes one JSON log line to stdout. ECS sends stdout to
// CloudWatch Logs, where JSON lines can be searched with Logs Insights.

const http = require('node:http');

const SERVICE = 'notify-svc';
// Image tag (git SHA) set by Terraform, so you can see which release answered.
const VERSION = process.env.APP_VERSION || 'dev';

function log(level, message, fields = {}) {
  console.log(JSON.stringify({ time: new Date().toISOString(), level, service: SERVICE, message, ...fields }));
}

function sendJson(res, status, body) {
  res.writeHead(status, { 'Content-Type': 'application/json' });
  res.end(JSON.stringify(body));
}

// Routes. The ALB forwards /notify and /notify/* here unchanged, so we answer
// on both /health (used by the ALB health check) and /notify/health.
const routes = {
  '/health': () => ({ status: 200, body: { status: 'ok', service: SERVICE } }),
  '/notify/health': () => ({ status: 200, body: { status: 'ok', service: SERVICE } }),
  '/notify': () => ({ status: 200, body: { notified: true, service: SERVICE, version: VERSION } }),
};

function createServer() {
  return http.createServer((req, res) => {
    const started = process.hrtime.bigint();
    const path = new URL(req.url, 'http://localhost').pathname;
    const route = routes[path];

    let result;
    if (req.method !== 'GET') {
      result = { status: 405, body: { error: 'method not allowed' } };
    } else if (!route) {
      result = { status: 404, body: { error: 'not found' } };
    } else {
      result = route();
    }

    sendJson(res, result.status, result.body);

    log('info', 'request handled', {
      method: req.method,
      path,
      status: result.status,
      durationMs: Number(process.hrtime.bigint() - started) / 1e6,
    });
  });
}

module.exports = { createServer };

// Only listen when run directly (`node src/server.js`), not when a test imports it.
if (require.main === module) {
  const port = Number(process.env.PORT || 3000);
  const server = createServer();
  server.listen(port, () => log('info', 'listening', { port }));

  // ECS sends SIGTERM before stopping a task. Stop taking new connections and
  // let in-flight requests finish, then exit.
  process.on('SIGTERM', () => {
    log('info', 'SIGTERM received, shutting down');
    server.close(() => process.exit(0));
  });
}
