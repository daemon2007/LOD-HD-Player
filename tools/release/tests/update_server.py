"""A small stand-in for GitHub's release downloads, on this PC only. Usage: update_server.py <folder>

Prints its port. 127.0.0.1 plays github.com and localhost plays GitHub's file server. The folder holds <tag>/<file> for each
release, latest.txt with the tag of the newest one, and mode.txt, which says how the ZIP is served. Every request for the ZIP
adds a line to log.txt: the mode and where the player asked to continue.
"""
import socket
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

root = Path(sys.argv[1])
lock = threading.Lock()
state = {'mode': None, 'count': 0}


def mode():
    """The mode, and how often the ZIP was asked for since it was set."""
    text = (root / 'mode.txt').read_text().strip() if (root / 'mode.txt').exists() else 'ok 0'
    with lock:
        if state['mode'] != text:
            state.update(mode=text, count=0)
        state['count'] += 1
        return text.split()[0], state['count']


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def redirect(self, address):
        self.send_response(302)
        self.send_header('Location', address)
        self.send_header('Content-Length', '0')
        self.end_headers()

    def do_GET(self):
        if (root / 'mode.txt').exists() and (root / 'mode.txt').read_text().startswith('offline'):
            return self.close_now()
        path = self.path.split('?')[0]
        github = self.headers['Host'].startswith('127.0.0.1')
        latest = root / 'latest.txt'
        if path == '/packs/LOD-4K-Pack.zip':
            path = '/cdn/LOD-4K-Pack.zip'
            github = False
        if github and path.endswith('/releases/latest/download/latest.json') and latest.exists():
            return self.redirect(path.replace('/latest/download/', f'/download/{latest.read_text().strip()}/'))
        if github and '/releases/download/' in path:
            return self.redirect(f'http://localhost:{self.server.server_port}/cdn/{path.split("/releases/download/")[1]}?sig=1')
        file = root / path.removeprefix('/cdn/')
        if github or not path.startswith('/cdn/') or not file.is_file():
            return self.send_error(404)
        data = file.read_bytes()
        if file.suffix != '.zip':
            return self.answer(200, data, {})
        name, count = mode()
        asked = self.headers['Range']
        with lock, (root / 'log.txt').open('a') as log:
            log.write(f'{name} {asked or "-"}\n')
        start = int(asked.removeprefix('bytes=').removesuffix('-')) if asked else 0
        if name == 'elsewhere':
            return self.redirect(f'http://127.0.0.1:{self.server.server_port}/evil.zip')
        if name == 'missing':
            return self.send_error(404)
        if name == 'busy' and count < 3:
            return self.send_error(503)
        if name == 'dead' or name == 'flicker' and count % 2:
            return self.close_now()
        if name in ('bad', 'badonce') and (name == 'bad' or count == 1):
            data = bytes([data[0] ^ 1]) + data[1:]
        if name == 'norange':
            start = 0
        if name == 'longer':
            data += b'extra'
        wrong = 7 if name == 'wrongplace' and start else 0
        header = {'Content-Range': f'bytes {start + wrong}-{len(data) - 1}/{len(data)}'} if start else {}
        # A dropped connection announces everything and sends a third of the file.
        part = len(data) // 3 if name in ('drop', 'flicker') or name in ('norange', 'stall', 'droponce') and count == 1 else None
        self.answer(206 if start else 200, data[start:], header, part, stall=name == 'stall' and count == 1, slow=name == 'slow')

    def close_now(self):
        self.close_connection = True
        self.connection.shutdown(socket.SHUT_RDWR)

    def answer(self, status, data, header, part=None, stall=False, slow=False):
        self.send_response(status)
        self.send_header('Content-Length', str(len(data)))
        for key, value in header.items():
            self.send_header(key, value)
        self.end_headers()
        try:
            if slow:
                for at in range(0, len(data), 65536):
                    self.wfile.write(data[at:at + 65536])
                    time.sleep(0.1)
            else:
                self.wfile.write(data[:part])
            self.wfile.flush()
            if stall:
                time.sleep(30)
        except OSError:
            pass


class Server6(ThreadingHTTPServer):
    address_family = socket.AF_INET6


server = ThreadingHTTPServer(('127.0.0.1', 0), Handler)
try:
    # localhost is tried as ::1 first.
    threading.Thread(target=Server6(('::1', server.server_port), Handler).serve_forever, daemon=True).start()
except OSError:
    pass
print(server.server_port, flush=True)
server.serve_forever()
