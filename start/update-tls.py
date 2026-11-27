import base64
import json
import ssl
from pathlib import Path
from urllib.request import Request, urlopen

service_account = Path("/var/run/secrets/kubernetes.io/serviceaccount")
certificate_dir = Path("/acme/certificates")
token = service_account.joinpath("token").read_text().strip()
context = ssl.create_default_context(cafile=str(service_account / "ca.crt"))
data = {
    "tls.crt": base64.b64encode(certificate_dir.joinpath("pi.miklyx.de.crt").read_bytes()).decode(),
    "tls.key": base64.b64encode(certificate_dir.joinpath("pi.miklyx.de.key").read_bytes()).decode(),
}
request = Request(
    "https://kubernetes.default.svc/api/v1/namespaces/start/secrets/start-page-public-tls",
    data=json.dumps({"data": data}).encode(),
    headers={
        "Authorization": f"Bearer {token}",
        "Content-Type": "application/merge-patch+json",
    },
    method="PATCH",
)
with urlopen(request, context=context, timeout=20) as response:
    if response.status != 200:
        raise RuntimeError(f"Failed to update TLS Secret: HTTP {response.status}")
print("TLS Secret updated")
