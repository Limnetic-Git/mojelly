# Mojelly — лицензия MIT, © 2026 Limnetic (LICENSE).
# Mojolt — лицензия MIT, © 2026 ersh04 (licenses/Mojolt-MIT.txt).
# mojo-websockets — лицензия MIT, © 2024 Manuel Saelices
# (licenses/mojo-websockets-MIT.txt).

import http.client
import os
import socket
import subprocess
import time
import unittest
import urllib.request


class TestRedirectE2E(unittest.TestCase):
    BASE = "http://127.0.0.1:8080"
    server_proc = None

    @classmethod
    def setUpClass(cls):
        if not os.path.exists("./server"):
            subprocess.run(["bash", "build.sh"], check=True)

        cls.server_proc = subprocess.Popen(
            ["./server"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.PIPE,
        )

        deadline = time.time() + 10.0
        while time.time() < deadline:
            if cls.server_proc.poll() is not None:
                err = cls.server_proc.stderr.read().decode("utf-8", errors="replace")
                raise RuntimeError(f"./server exited prematurely:\n{err}")
            try:
                with socket.create_connection(("127.0.0.1", 8080), timeout=0.5):
                    return
            except OSError:
                time.sleep(0.1)

        cls.tearDownClass()
        raise RuntimeError("Timed out waiting for ./server on 127.0.0.1:8080")

    @classmethod
    def tearDownClass(cls):
        if cls.server_proc is not None:
            cls.server_proc.terminate()
            try:
                cls.server_proc.wait(timeout=3)
            except subprocess.TimeoutExpired:
                cls.server_proc.kill()
                cls.server_proc.wait()
            if cls.server_proc.stderr:
                cls.server_proc.stderr.close()
            cls.server_proc = None
