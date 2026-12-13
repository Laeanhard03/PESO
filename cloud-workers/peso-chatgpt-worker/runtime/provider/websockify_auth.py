import base64
import hmac
from pathlib import Path

from websockify.auth_plugins import AuthenticationError


class FileBasicHTTPAuth:
    """Basic HTTP authentication using a short-lived credential file in tmpfs."""

    def __init__(self, src=None):
        if not src:
            raise ValueError("an authentication-source file is required")
        self.source_path = Path(src)

    def authenticate(self, headers, target_host, target_port):
        header = headers.get("Authorization") or headers.get("authorization") or ""
        if not header.startswith("Basic "):
            self._challenge()

        try:
            decoded = base64.b64decode(header[6:], validate=True).decode("utf-8")
            supplied = decoded.strip()
            expected = self.source_path.read_text(encoding="utf-8").strip()
        except (ValueError, OSError, UnicodeDecodeError):
            self._challenge()

        if not hmac.compare_digest(supplied, expected):
            self._challenge()

    @staticmethod
    def _challenge():
        raise AuthenticationError(
            response_code=401,
            response_headers={"WWW-Authenticate": 'Basic realm="PESO JobKonek Remote Desktop"'},
            response_msg="Authentication required",
        )
