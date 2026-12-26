import importlib.util
import json
from pathlib import Path
import threading
import uuid
from urllib.request import Request, urlopen
from urllib.error import HTTPError

spec = importlib.util.spec_from_file_location("relay", Path(__file__).resolve().parents[1] / "Scripts/party-relay.py")
relay = importlib.util.module_from_spec(spec)
spec.loader.exec_module(relay)
server = relay.HTTPServer(("127.0.0.1", 0), relay.Relay)
threading.Thread(target=server.serve_forever, daemon=True).start()
url = "http://127.0.0.1:%d/party" % server.server_port
headers = {"X-Room":str(uuid.uuid4()), "X-Host":str(uuid.uuid4())}
guest = {"X-Room": headers["X-Room"]}
for t, playing, speed in [(10,True,1), (12,False,1), (56,True,1.5)]:
    payload = dict(seconds=t, duration=120, rate=speed, playing=playing)
    body = json.dumps(payload).encode()
    with urlopen(Request(url, body, headers),timeout=3) as response:
        assert response.status == 200
    with urlopen(Request(url, headers=guest),timeout=3) as response:
        incoming = json.load(response)
        assert 0 <= incoming.pop("age") < 3 and incoming == payload
try:
    urlopen(Request(url,body,dict(guest,**{"X-Host":str(uuid.uuid4())})),timeout=3)
    raise AssertionError("Guest changed playback")
except HTTPError as error:
    assert error.code == 403
server.shutdown()
server.server_close()
print("Watch Party publish, join, pause, seek and host checks passed")
