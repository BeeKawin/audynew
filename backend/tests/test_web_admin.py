import json
import unittest
from unittest.mock import patch

import httpx
from fastapi import FastAPI
from fastapi.testclient import TestClient

from app.routers import web_admin


ORIGIN = "https://demo.audy.example"
PASSWORD = "test-gate-password"
CONFIG = {
    "WEB_ADMIN_ORIGIN": ORIGIN,
    "WEB_ADMIN_PASSWORD": PASSWORD,
    "WEB_ADMIN_SUPABASE_URL": "https://auth.example.test",
    "WEB_ADMIN_SUPABASE_PUBLISHABLE_KEY": "test-publishable-key",
    "WEB_ADMIN_STUDENT_EMAIL": "student@example.test",
    "WEB_ADMIN_STUDENT_PASSWORD": "test-student-password",
    "WEB_ADMIN_CARETAKER_EMAIL": "caretaker@example.test",
    "WEB_ADMIN_CARETAKER_PASSWORD": "test-caretaker-password",
}


class WebAdminTest(unittest.TestCase):
    def setUp(self):
        self.enterContext(patch.multiple(web_admin.settings, **CONFIG))
        self.enterContext(patch.object(web_admin, "_access", web_admin.DemoAccess()))
        app = FastAPI()
        app.include_router(web_admin.router)
        self.api = self.enterContext(TestClient(app, headers={"Origin": ORIGIN}))

    def unlock(self, password=PASSWORD):
        return self.api.post("/api/web-admin/unlock", json={"password": password})

    def sign_in(self, grant, mode):
        return self.api.post(
            "/api/web-admin/sign-in", json={"grant": grant, "mode": mode}
        )

    def test_disabled_gate_rejects_sign_in(self):
        with patch.object(web_admin.settings, "WEB_ADMIN_PASSWORD", ""):
            self.assertEqual(self.unlock().status_code, 503)

    def test_wrong_origin_password_and_forged_grant_are_rejected(self):
        wrong_origin = self.api.post(
            "/api/web-admin/unlock",
            headers={"Origin": "https://other.example"},
            json={"password": PASSWORD},
        )
        self.assertEqual(wrong_origin.status_code, 403)
        bad_password = self.unlock("incorrect")
        self.assertEqual(bad_password.status_code, 401)
        self.assertNotIn("grant", bad_password.json())
        self.assertEqual(self.sign_in("forged", "student").status_code, 401)

    def test_password_attempts_are_limited(self):
        for _ in range(web_admin.ATTEMPTS_PER_CLIENT):
            self.assertEqual(self.unlock("incorrect").status_code, 401)
        self.assertEqual(self.unlock().status_code, 429)

    def test_configured_roles_get_regular_sessions_and_grants_are_single_use(self):
        requested = []

        def supabase(request):
            if request.url.path == "/auth/v1/token":
                login = json.loads(request.content)
                prefix = login["email"].split("@")[0]
                requested.append(login)
                self.assertEqual(request.url.params["grant_type"], "password")
                return httpx.Response(200, json={
                    "access_token": f"access-{prefix}",
                    "refresh_token": f"refresh-{prefix}",
                    "user": {"id": prefix},
                })
            self.assertEqual(request.url.path, "/rest/v1/profiles")
            account = request.url.params["id"]
            return httpx.Response(200, json=[
                {"role": "child" if account == "eq.student" else "caretaker"}
            ])

        client_type = httpx.AsyncClient
        with patch.object(httpx, "AsyncClient", side_effect=lambda **kwargs: client_type(
            transport=httpx.MockTransport(supabase), **kwargs
        )):
            for mode in ("student", "caretaker"):
                with self.subTest(mode=mode):
                    unlocked = self.unlock()
                    self.assertEqual(unlocked.status_code, 200)
                    self.assertEqual(unlocked.headers["Cache-Control"], "no-store")
                    grant = unlocked.json()["grant"]
                    response = self.sign_in(grant, mode)
                    self.assertEqual(response.status_code, 200)
                    self.assertEqual(response.headers["Cache-Control"], "no-store")
                    self.assertEqual(response.json(), {"refresh_token": f"refresh-{mode}"})
                    self.assertEqual(self.sign_in(grant, mode).status_code, 401)
        self.assertEqual(requested, [
            {"email": f"{mode}@example.test", "password": f"test-{mode}-password"}
            for mode in ("student", "caretaker")
        ])

    def test_expired_grant_cannot_request_a_session(self):
        with patch.object(web_admin, "monotonic", return_value=10):
            grant = self.unlock().json()["grant"]
        with patch.object(web_admin, "monotonic", return_value=10 + web_admin.UNLOCK_LIFETIME):
            self.assertEqual(self.sign_in(grant, "student").status_code, 401)
