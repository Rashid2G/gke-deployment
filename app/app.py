import os
import threading
from flask import Flask, jsonify

app = Flask(__name__)

_lock = threading.Lock()
_visitor_count = 0


@app.route("/", methods=["GET"])
def count_visitors():
    global _visitor_count
    with _lock:
        _visitor_count += 1
        current = _visitor_count
    return jsonify({"visitor_count": current})


@app.route("/health", methods=["GET"])
def health():
    return jsonify({"status": "ok"})


if __name__ == "__main__":
    port = int(os.environ.get("PORT", 8080))
    app.run(host="0.0.0.0", port=port)
