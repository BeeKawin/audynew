import hmac
import secrets
from collections import deque
from time import monotonic
from typing import Literal

import httpx
from fastapi import APIRouter, HTTPException, Request, Response
from pydantic import BaseModel, SecretStr

from app.config import settings


router = APIRouter(prefix="/api/web-admin", tags=["Web demo access"])

DemoMode = Literal["student", "caretaker"]
DEMO_ROLES = {
    "student": frozenset({"child"}),
    "caretaker": frozenset({"caretaker", "parent", "teacher"}),
}
UNLOCK_LIFETIME = 180
ATTEMPT_WINDOW = 60
ATTEMPTS_PER_CLIENT = 6
MAX_ATTEMPTS = 120
MAX_GRANTS = 360


class UnlockRequest(BaseModel):
    password: SecretStr


class DemoLoginRequest(BaseModel):
    grant: SecretStr
    mode: DemoMode


class DemoAccess:
    """Short-lived, single-use grants for the two configured demo accounts."""

    def __init__(self):
        self.attempts: deque[tuple[float, str]] = deque()
        self.grants: dict[str, tuple[float, str]] = {}

    def unlock(self, password: str, client: str) -> str:
        now = monotonic()
        while self.attempts and now - self.attempts[0][0] >= ATTEMPT_WINDOW:
            self.attempts.popleft()
        if len(self.attempts) >= MAX_ATTEMPTS or sum(
            address == client for _, address in self.attempts
        ) >= ATTEMPTS_PER_CLIENT:
            raise HTTPException(429, "Try again in a minute", headers={"Retry-After": "60"})
        self.attempts.append((now, client))
        if not hmac.compare_digest(password.encode(), settings.WEB_ADMIN_PASSWORD.encode()):
            raise HTTPException(401, "Incorrect password")

        self.grants = {
            token: entry for token, entry in self.grants.items() if entry[0] > now
        }
        if len(self.grants) >= MAX_GRANTS:
            raise HTTPException(429, "Try again in a minute")
        token = secrets.token_urlsafe(32)
        self.grants[token] = (now + UNLOCK_LIFETIME, client)
        return token

    def consume(self, token: str, client: str) -> None:
        grant = self.grants.get(token)
        if grant is None or grant[0] <= monotonic() or grant[1] != client:
            raise HTTPException(401, "Enter the admin password again")
        del self.grants[token]


_access = DemoAccess()


def _client_address(request: Request) -> str:
    if not all((
        settings.WEB_ADMIN_ORIGIN,
        settings.WEB_ADMIN_PASSWORD,
        settings.WEB_ADMIN_SUPABASE_URL,
        settings.WEB_ADMIN_SUPABASE_PUBLISHABLE_KEY,
        settings.WEB_ADMIN_STUDENT_EMAIL,
        settings.WEB_ADMIN_STUDENT_PASSWORD,
        settings.WEB_ADMIN_CARETAKER_EMAIL,
        settings.WEB_ADMIN_CARETAKER_PASSWORD,
    )):
        raise HTTPException(503, "Demo login is unavailable")
    if request.headers.get("origin") != settings.WEB_ADMIN_ORIGIN:
        raise HTTPException(403, "Demo login is unavailable on this site")
    return request.client.host if request.client else ""


async def _demo_session(mode: DemoMode) -> str:
    if mode == "student":
        email, password = (
            settings.WEB_ADMIN_STUDENT_EMAIL, settings.WEB_ADMIN_STUDENT_PASSWORD
        )
    else:
        email, password = (
            settings.WEB_ADMIN_CARETAKER_EMAIL, settings.WEB_ADMIN_CARETAKER_PASSWORD
        )

    url = settings.WEB_ADMIN_SUPABASE_URL
    headers = {"apikey": settings.WEB_ADMIN_SUPABASE_PUBLISHABLE_KEY}
    async with httpx.AsyncClient(timeout=8) as client:
        auth = await client.post(
            f"{url}/auth/v1/token",
            params={"grant_type": "password"},
            headers=headers,
            json={"email": email, "password": password},
        )
        auth.raise_for_status()
        session = auth.json()
        refresh = session["refresh_token"]
        access = session["access_token"]
        user_id = session["user"]["id"]
        if not all(isinstance(value, str) and value for value in (refresh, access, user_id)):
            raise ValueError("Incomplete Supabase session")

        profile = await client.get(
            f"{url}/rest/v1/profiles",
            params={"id": f"eq.{user_id}", "select": "role", "limit": "1"},
            headers={**headers, "Authorization": f"Bearer {access}"},
        )
        profile.raise_for_status()
        rows = profile.json()
        if not (
            isinstance(rows, list)
            and rows
            and isinstance(rows[0], dict)
            and rows[0].get("role") in DEMO_ROLES[mode]
        ):
            raise ValueError("Unexpected demo account role")
        return refresh


@router.post("/unlock")
async def unlock(data: UnlockRequest, request: Request, response: Response):
    address = _client_address(request)
    response.headers["Cache-Control"] = "no-store"
    return {"grant": _access.unlock(data.password.get_secret_value(), address)}


@router.post("/sign-in")
async def sign_in(data: DemoLoginRequest, request: Request, response: Response):
    address = _client_address(request)
    _access.consume(data.grant.get_secret_value(), address)
    try:
        refresh_token = await _demo_session(data.mode)
    except (httpx.HTTPError, KeyError, TypeError, ValueError) as error:
        raise HTTPException(502, "Could not sign in to the demo account") from error
    response.headers["Cache-Control"] = "no-store"
    return {"refresh_token": refresh_token}
