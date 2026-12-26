#!/usr/bin/env python3
"""Synthetic upstream endpoint for isolated beta013 DIRECT forwarding.

It binds only the reserved bench address, serves one constant response
and reads no files. Both ports are deliberately listening: the router
must permit 8080 and deny 8081 from the downstream test host.
"""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import threading

ADDRESS = "198.18.254.2"
BODY = b"NIKAS_DIRECT_OK\n"


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path != "/":
            self.send_error(404)
            return
        print(f"SOURCE={self.client_address[0]} PORT={self.server.server_port}",
              flush=True)
        self.send_response(200)
        self.send_header("Content-Type", "text/plain")
        self.send_header("Content-Length", str(len(BODY)))
        self.end_headers()
        self.wfile.write(BODY)

    def log_message(self, fmt, *args):
        # Do not log request paths, headers or query strings.
        pass


def main():
    allowed = ThreadingHTTPServer((ADDRESS, 8080), Handler)
    try:
        forbidden = ThreadingHTTPServer((ADDRESS, 8081), Handler)
    except BaseException:
        allowed.server_close()
        raise
    thread = threading.Thread(target=forbidden.serve_forever, daemon=True)
    thread.start()
    print(f"DIRECT_TEST_SERVER_READY {ADDRESS}:8080,8081", flush=True)
    try:
        allowed.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        forbidden.shutdown()
        thread.join()
        allowed.server_close()
        forbidden.server_close()


if __name__ == "__main__":
    main()
