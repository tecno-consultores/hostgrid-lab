#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Ground-Truth runtime verifier for hostgrid-lab (exercises real /upstream/server :ro)."""

from __future__ import annotations

import asyncio
import base64
import http.server
import io
import ipaddress
import json
import os
import re
import secrets
import socket
import socketserver
import sys
import tarfile
import threading
from datetime import UTC, datetime
from pathlib import Path
from types import SimpleNamespace
from typing import Any, cast

UPSTREAM = Path(os.environ.get("LAB_UPSTREAM_DIR", "/upstream"))
SANDBOX = Path(os.environ.get("LAB_SANDBOX_DIR", "/sandbox"))
sys.path.insert(0, str(UPSTREAM / "server"))

import httpx
from app.core.config import Settings
from app.core.errors import DomainError
from app.core.rate_limit import extract_client_ip
from app.core.security import create_access_token, decode_access_token
from app.core.syslog_sink import SyslogSiemSink
from app.db.base import create_engine_and_sessionmaker
from app.db.models import AuditLog
from app.db.role_bootstrap import (
    build_role_bootstrap_statements,
    provision_runtime_pg_role,
)
from app.db.schema import init_schema
from app.main import _is_https_request, create_app
from app.mcp.tools import MCP_TOOLS
from app.services.alerts_service import _is_ip_blocked
from app.services.artifacts.tool_bundles import (
    _validate_provided_signature,
    _validate_tool_tarball,
)
from app.services.cve.ecosystems import resolve_ecosystem
from app.services.worm import append_audit_log, verify_audit_chain
from fastapi import Request
from pydantic import ValidationError
from sqlalchemy import update


def _fake_request(
    *, client_host: str, headers: dict[str, str], settings: Settings | None = None
) -> Request:
    fake: Any = SimpleNamespace(
        client=SimpleNamespace(host=client_host),
        headers={k.lower(): v for k, v in headers.items()},
        url=SimpleNamespace(scheme="http"),
        app=SimpleNamespace(state=SimpleNamespace(settings=settings)),
    )
    return cast(Request, fake)


async def scenario_01_virgin() -> None:
    valid_keyring = json.dumps({"k1": base64.b64encode(secrets.token_bytes(32)).decode("ascii")})
    prod_settings = Settings(
        HOSTGRID_ENV="production",
        HOSTGRID_JWT_SECRET=secrets.token_hex(32),
        HOSTGRID_AUDIT_HMAC_KEY=secrets.token_hex(32),
        DATABASE_URL="postgresql+asyncpg://u:p@127.0.0.1:5432/hostgrid_unused",
        HOSTGRID_VAULT_KEYRING_JSON=valid_keyring,
    )
    app = create_app(prod_settings)
    try:
        transport = httpx.ASGITransport(app=app)
        async with httpx.AsyncClient(transport=transport, base_url="http://testserver") as client:
            assert (await client.get("/docs")).status_code == 404
            assert (await client.get("/openapi.json")).status_code == 404
            unauth = await client.get("/api/v1/hosts")
            assert unauth.status_code == 401
            assert unauth.headers["x-frame-options"] == "DENY"
            assert unauth.headers["x-content-type-options"] == "nosniff"
    finally:
        await app.state.engine.dispose()


async def scenario_02_nominal_worm() -> None:
    db_file = SANDBOX / "02-nominal-agent-enrollment-and-worm" / "nominal.db"
    hmac_key = secrets.token_hex(24)
    os.environ["HOSTGRID_AUDIT_HMAC_KEY"] = hmac_key
    engine, factory = create_engine_and_sessionmaker(f"sqlite+aiosqlite:///{db_file}")
    await init_schema(engine)
    try:
        assert resolve_ecosystem("Red Hat", "9.4") == "RedHat:9"
        async with factory() as session:
            await append_audit_log(
                session,
                actor_id=None,
                actor_username="lab-admin",
                action="host.enrolled",
                resource_type="host",
                resource_id="h-1",
            )
            await session.commit()
            res = await verify_audit_chain(session, hmac_key=hmac_key)
            assert res.valid is True and res.checked_records == 1
    finally:
        os.environ.pop("HOSTGRID_AUDIT_HMAC_KEY", None)
        await engine.dispose()


async def scenario_03_xff_proto_multiworker() -> None:
    cidrs = (ipaddress.ip_network("172.16.0.0/12"),)
    proxied = _fake_request(
        client_host="172.18.0.5",
        headers={"x-forwarded-for": "198.51.100.1, 203.0.113.9, 172.18.0.2"},
    )
    assert (
        extract_client_ip(proxied, trust_proxy_headers=True, trusted_proxy_cidrs=cidrs)
        == "203.0.113.9"
    )
    spoofed = _fake_request(
        client_host="198.51.100.77",
        headers={"x-forwarded-for": "10.0.0.1"},
    )
    assert (
        extract_client_ip(spoofed, trust_proxy_headers=True, trusted_proxy_cidrs=cidrs)
        == "198.51.100.77"
    )
    no_trust = Settings(
        HOSTGRID_ENV="testing",
        HOSTGRID_JWT_SECRET=secrets.token_hex(32),
        HOSTGRID_TRUST_PROXY_HEADERS=False,
    )
    assert (
        _is_https_request(
            _fake_request(
                client_host="172.18.0.5",
                headers={"x-forwarded-proto": "https"},
                settings=no_trust,
            )
        )
        is False
    )
    try:
        Settings(
            HOSTGRID_ENV="testing",
            HOSTGRID_JWT_SECRET=secrets.token_hex(32),
            HOSTGRID_UVICORN_WORKERS=2,
            HOSTGRID_RATE_LIMIT_BACKEND="memory",
        )
    except ValidationError:
        pass
    else:
        raise AssertionError("Multi-worker + memory rate-limit did NOT fail fast")


async def scenario_04_worm_tamper_and_role() -> None:
    db_file = SANDBOX / "04-degraded-worm-hmac-tamper-trap" / "worm.db"
    hmac_key = secrets.token_hex(24)
    os.environ["HOSTGRID_AUDIT_HMAC_KEY"] = hmac_key
    engine, factory = create_engine_and_sessionmaker(f"sqlite+aiosqlite:///{db_file}")
    await init_schema(engine)
    try:
        assert await provision_runtime_pg_role(engine, role_name="hostgrid_app", password="x" * 20) is False
        async with factory() as session:
            await append_audit_log(
                session,
                actor_id=None,
                actor_username="lab-admin",
                action="patch.approved",
                resource_type="plan",
                resource_id="p-1",
            )
            await session.commit()
            await session.execute(
                update(AuditLog).where(AuditLog.seq_num == 1).values(action="tampered")
            )
            await session.commit()
            res = await verify_audit_chain(session, hmac_key=hmac_key)
            assert res.valid is False, "Tampered WORM chain was NOT detected"
    finally:
        os.environ.pop("HOSTGRID_AUDIT_HMAC_KEY", None)
        await engine.dispose()

    stmts = "\n".join(build_role_bootstrap_statements("hostgrid_app", secrets.token_hex(16)))
    assert "NOSUPERUSER" in stmts and "NOBYPASSRLS" in stmts


async def scenario_05_ed25519_gzipbomb_ssrf() -> None:
    unconfigured = Settings(
        HOSTGRID_ENV="testing",
        HOSTGRID_JWT_SECRET=secrets.token_hex(32),
        HOSTGRID_BUNDLE_SIGNING_PUBKEY_B64="",
    )
    fake_sig = base64.b64encode(b"\x01" * 64).decode("ascii")
    try:
        _validate_provided_signature(unconfigured, b"manifest", fake_sig)
    except DomainError as exc:
        assert exc.status_code == 422
    else:
        raise AssertionError("64B signature without PUBKEY did NOT fail closed")

    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w:gz") as tf:
        info = tarfile.TarInfo(name="bomb.bin")
        data = b"\x00" * (128 * 1024)
        info.size = len(data)
        tf.addfile(info, io.BytesIO(data))
    try:
        _validate_tool_tarball(buf.getvalue(), max_uncompressed_bytes=32 * 1024)
    except DomainError as exc:
        assert exc.status_code == 422
    else:
        raise AssertionError("Gzip-bomb tarball was NOT blocked")

    for bad_ip in ("100.64.0.1", "100.100.100.200", "::ffff:169.254.169.254", "169.254.169.254"):
        assert _is_ip_blocked(ipaddress.ip_address(bad_ip)) is True, bad_ip


async def scenario_06_session_ttl_and_mcp_poisoning() -> None:
    from uuid import uuid4

    secret = secrets.token_hex(32)
    tok, _ = create_access_token(
        user_id=uuid4(),
        username="admin",
        role="admin",
        secret=secret,
        expire_minutes=15,
        session_started_at=int(datetime.now(UTC).timestamp()),
    )
    claims = decode_access_token(tok, secret=secret)
    assert "sat" in claims and isinstance(claims["sat"], int)

    poison_res = [
        re.compile(r"ignore\s+(?:all\s+)?(?:previous|prior|above)\s+instructions?", re.IGNORECASE),
        re.compile(r"\bsystem\s*prompt\b", re.IGNORECASE),
        re.compile(r"</?(?:system|assistant|tool_call|instructions?)\b", re.IGNORECASE),
        re.compile(r"[\u200B-\u200F\u202A-\u202E\u2066-\u2069\uFEFF]"),
    ]
    assert len(MCP_TOOLS) >= 9
    for spec in MCP_TOOLS:
        for pat in poison_res:
            assert not pat.search(spec.description), f"Tool Poisoning matched in {spec.name}"

    qa_compose_exec = "\n".join(
        line for line in (UPSTREAM / "docker-compose.qa.yml").read_text(encoding="utf-8").splitlines()
        if not line.lstrip().startswith("#")
    )
    make_sh_exec = "\n".join(
        line for line in (UPSTREAM / "scripts/make-in-docker.sh").read_text(encoding="utf-8").splitlines()
        if not line.lstrip().startswith("#")
    )
    assert "/var/run/docker.sock" not in qa_compose_exec
    assert "/var/run/docker.sock" not in make_sh_exec

    # HostGrid v0.3.3+: Launchpad-only Linux packaging invariant (zero local .deb/.rpm builders)
    assert not (UPSTREAM / "tools-packaging/build_linux_packages.sh").exists()
    assert not (UPSTREAM / "deploy/Dockerfile.packager").exists()
    makefile_txt = (UPSTREAM / "Makefile").read_text(encoding="utf-8")
    assert "\npackage-linux:" not in f"\n{makefile_txt}"


async def scenario_07_chaos_proxy_and_ha() -> None:
    state = {"inject_503": True}

    class _ChaosHandler(http.server.BaseHTTPRequestHandler):
        def do_GET(self) -> None:
            if state["inject_503"]:
                self.send_response(503)
                self.end_headers()
                self.wfile.write(b'{"error":"chaos_503"}')
                return
            self.send_response(200)
            self.end_headers()
            self.wfile.write(b'{"status":"ok"}')

        def log_message(self, _fmt: str, *_args: Any) -> None:
            return

    with socketserver.TCPServer(("127.0.0.1", 0), _ChaosHandler) as httpd:
        port = httpd.server_address[1]
        t = threading.Thread(target=httpd.serve_forever, daemon=True)
        t.start()
        try:
            async with httpx.AsyncClient(timeout=3.0) as client:
                r503 = await client.get(f"http://127.0.0.1:{port}/healthz")
                assert r503.status_code == 503
                state["inject_503"] = False
                r200 = await client.get(f"http://127.0.0.1:{port}/healthz")
                assert r200.status_code == 200
        finally:
            httpd.shutdown()

    udp = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    udp.bind(("127.0.0.1", 0))
    udp.settimeout(2.0)
    try:
        sink = SyslogSiemSink(f"udp://127.0.0.1:{udp.getsockname()[1]}")
        assert sink.emit(severity=5, msgid="lab.test", message="ok") is True
        assert sink.flush(timeout=2.0) is True
        pkt, _ = udp.recvfrom(2048)
        assert b"lab.test" in pkt
    finally:
        udp.close()

    client_ts = (UPSTREAM / "web/src/api/client.ts").read_text(encoding="utf-8")
    web_ep = (UPSTREAM / "web/docker-entrypoint.sh").read_text(encoding="utf-8")
    assert "UPLOAD_TIMEOUT_MS = 180_000" in client_ts
    assert "proxy_read_timeout 180s" in web_ep


SCENARIOS = [
    ("01-virgin-bootstrap-and-rbac", scenario_01_virgin),
    ("02-nominal-agent-enrollment-and-worm", scenario_02_nominal_worm),
    ("03-degraded-xff-proto-and-multiworker-trap", scenario_03_xff_proto_multiworker),
    ("04-degraded-worm-hmac-tamper-trap", scenario_04_worm_tamper_and_role),
    ("05-degraded-ed25519-gzipbomb-and-ssrf-trap", scenario_05_ed25519_gzipbomb_ssrf),
    ("06-degraded-session-ttl-and-mcp-poisoning", scenario_06_session_ttl_and_mcp_poisoning),
    ("07-socketless-chaos-proxy-and-ha-contracts", scenario_07_chaos_proxy_and_ha),
]


async def _run_all(args: list[str]) -> int:
    selected = SCENARIOS
    if len(args) == 2 and args[0] == "--scenario":
        selected = [(n, fn) for n, fn in SCENARIOS if n == args[1]]
        if not selected:
            print(f"Unknown scenario: {args[1]}", file=sys.stderr)
            return 2
    passed = 0
    for name, fn in selected:
        manifest = SANDBOX / name / "expected-findings.json"
        assert manifest.is_file(), f"Missing manifest: {manifest}"
        manifest_data = json.loads(manifest.read_text(encoding="utf-8"))
        assert isinstance(manifest_data, dict), f"Invalid manifest object: {manifest}"
        await fn()
        passed += 1
        print(f"PASS {name}")
    print(f"LAB_SUMMARY: hostgrid-lab {passed}/{len(selected)} scenarios passed")
    return 0


if __name__ == "__main__":
    raise SystemExit(asyncio.run(_run_all(sys.argv[1:])))
