"""HTTP integration checks; only Python standard library is required."""
import json
import os
from urllib.request import urlopen

BASE_URL = os.getenv("BASE_URL", "http://127.0.0.1:8000")


def get(path):
    with urlopen(BASE_URL + path, timeout=5) as response:
        assert response.status == 200, response.status
        return json.load(response)


root = get("/")
assert root["status"] == "online", root
assert root["env"] == "production", root
assert isinstance(root["uptime_seconds"], int), root
health = get("/health")
assert health["status"] == "healthy", health
assert health["database"] == "sqlite_connected", health
assert isinstance(health["timestamp"], int), health
print("PASS: / and /health", health)
