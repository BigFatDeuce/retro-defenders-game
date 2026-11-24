"""Sert la version navigateur (build/web) en local pour l'essayer (EX-258).

    python tools/build/serve_web.py [--port 8060]     puis ouvrir http://localhost:8060

Un fichier index.html ouvert directement depuis le disque ne marche pas : le navigateur refuse de charger le
moteur (WebAssembly) et le paquet du jeu hors d'un serveur. Les en-têtes d'isolement (COOP/COEP) sont envoyés
aussi, au cas où une version avec fils d'exécution serait exportée un jour ; l'export par défaut n'en a pas besoin.
"""
import functools
import http.server
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
WEB = ROOT / "build" / "web"


class Handler(http.server.SimpleHTTPRequestHandler):
    extensions_map = {**http.server.SimpleHTTPRequestHandler.extensions_map, ".wasm": "application/wasm", ".pck": "application/octet-stream"}

    def end_headers(self):
        self.send_header("Cross-Origin-Opener-Policy", "same-origin")
        self.send_header("Cross-Origin-Embedder-Policy", "require-corp")
        self.send_header("Cache-Control", "no-cache")
        super().end_headers()


def main():
    port = int(sys.argv[sys.argv.index("--port") + 1]) if "--port" in sys.argv else 8060
    if not (WEB / "index.html").exists():
        sys.exit(f"pas de version navigateur dans {WEB} : python tools/build/export_game.py web")
    srv = http.server.ThreadingHTTPServer(("127.0.0.1", port), functools.partial(Handler, directory=str(WEB)))
    print(f"Retro Defenders (navigateur) : http://localhost:{port}  —  Ctrl+C pour arrêter", flush=True)
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
