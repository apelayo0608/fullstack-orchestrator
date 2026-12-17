import type { Server } from 'node:http';

/**
 * Called by main.ts on the server returned by app.listen(). Slow clients that
 * trickle headers or bodies (slowloris) are cut off instead of holding sockets.
 */
export function hardenServer(server: Server): Server {
  server.headersTimeout = 20_000; // whole header block within 20 s
  server.requestTimeout = 30_000; // whole request within 30 s; raise only for upload routes served elsewhere
  server.maxHeadersCount = 100;
  server.maxRequestsPerSocket = 1_000;
  // Behind a load balancer, keep-alive must outlive its idle timeout (e.g. ALB 60 s -> 65_000).
  server.keepAliveTimeout = 5_000;
  return server;
}
