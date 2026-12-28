"""Zero-dependency Wi-Fi video receiver for iPhone Cleaner Pro (Windows).

Usage:
    python tools/windows_receiver.py --port 8080 --out received_videos
"""

import argparse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import re
import socket
from urllib.parse import unquote

CHUNK_SIZE = 1024 * 1024  # 1 MiB streaming chunks


def sanitize_filename(raw_name: str) -> str:
    decoded = unquote(raw_name or "video.mov")
    name = Path(decoded).name
    name = re.sub(r'[<>:"/\\|?*\x00-\x1f]', "_", name).strip()
    return name or "video.mov"


def unique_path(folder: Path, filename: str) -> Path:
    candidate = folder / filename
    if not candidate.exists():
        return candidate
    stem = candidate.stem
    suffix = candidate.suffix
    counter = 1
    while True:
        alt = folder / f"{stem}_{counter}{suffix}"
        if not alt.exists():
            return alt
        counter += 1


def detect_lan_ip() -> str:
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        sock.connect(("8.8.8.8", 80))
        return sock.getsockname()[0]
    except OSError:
        return "127.0.0.1"
    finally:
        sock.close()


def make_handler(output_dir: Path):
    class UploadHandler(BaseHTTPRequestHandler):
        def do_GET(self):
            if self.path.rstrip("/") == "/health":
                body = f"OK ({output_dir.resolve()})".encode("utf-8")
                self.send_response(200)
                self.send_header("Content-Type", "text/plain; charset=utf-8")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)
                return
            self.send_response(404)
            self.end_headers()

        def do_PUT(self):
            if self.path.rstrip("/") != "/upload":
                self.send_response(404)
                self.end_headers()
                return

            content_length_raw = self.headers.get("Content-Length")
            if not content_length_raw:
                self._respond(411, "Missing Content-Length header")
                return

            try:
                expected_bytes = int(content_length_raw)
            except ValueError:
                self._respond(400, "Invalid Content-Length header")
                return

            filename = sanitize_filename(self.headers.get("X-Filename", "video.mov"))
            output_dir.mkdir(parents=True, exist_ok=True)
            final_path = unique_path(output_dir, filename)
            temp_path = final_path.with_suffix(final_path.suffix + ".part")

            received = 0
            try:
                with temp_path.open("wb") as f:
                    while received < expected_bytes:
                        to_read = min(CHUNK_SIZE, expected_bytes - received)
                        chunk = self.rfile.read(to_read)
                        if not chunk:
                            break
                        f.write(chunk)
                        received += len(chunk)

                if received != expected_bytes:
                    temp_path.unlink(missing_ok=True)
                    self._respond(400, f"Incomplete upload: got {received}/{expected_bytes} bytes")
                    return

                temp_path.replace(final_path)
            except OSError as exc:
                temp_path.unlink(missing_ok=True)
                self._respond(500, f"Disk error: {exc}")
                return

            mb = received / (1024 * 1024)
            print(f"[SAVED] {final_path.name} ({mb:.1f} MB) -> {final_path}")
            self._respond(200, f"Saved {final_path.name} ({received} bytes)")

        def _respond(self, code: int, message: str):
            body = message.encode("utf-8")
            self.send_response(code)
            self.send_header("Content-Type", "text/plain; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, format, *args):
            print(f"[{self.client_address[0]}] {format % args}")

    return UploadHandler


def main():
    parser = argparse.ArgumentParser(description="Receive large videos from ClearCleaner over Wi-Fi.")
    parser.add_argument("--port", type=int, default=8080, help="Port to listen on (default: 8080)")
    parser.add_argument("--out", default="received_videos", help="Destination folder (default: received_videos)")
    args = parser.parse_args()

    out_dir = Path(args.out).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)

    lan_ip = detect_lan_ip()
    server = ThreadingHTTPServer(("0.0.0.0", args.port), make_handler(out_dir))
    print("iPhone Cleaner Pro PC Receiver running!")
    print(f"  Saving to : {out_dir}")
    print(f"  iPhone URL: http://{lan_ip}:{args.port}")
    print("  Press Ctrl+C to stop.")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\nStopping receiver.")
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
