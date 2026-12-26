"""3x-UI panel manager — the port of the legacy ``bash.sh`` option-9
"Panel 3x-ui Integration" (``xui_manage``) into the web dashboard.

The legacy terminal menu let the operator, from a root shell:

* re-check the 3x-ui API connection **and** the panel's TLS certificate;
* change the stored 3x-ui URL / API token (here: URL + username + password);
* delete the saved credentials;
* add countries to 3x-ui (clone inbounds) / delete managed countries;
* view managed countries.

This module brings that surface into the authenticated web panel so the
operator can manage the 3x-ui panel entirely from the dashboard — including
adding **arbitrary** inbounds (any JSON payload the operator wants) and
deleting them, not just the country clones the wizard creates.

All endpoints require a valid session cookie (see
:func:`panel.auth.get_current_user`) and live under ``/api/dashboard/xui``.
Credentials are read from / written to the same encrypted ``XuiLink``
singleton the wizard uses, so the two surfaces stay consistent.
"""

from __future__ import annotations

import contextlib
import json
import logging
import subprocess
from pathlib import Path
from typing import Annotated, Any

from fastapi import APIRouter, Depends, HTTPException, status
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from ..auth import decrypt_creds, encrypt_creds, get_current_user
from ..db import get_db
from ..models import XuiLink
from .xui_client import XuiClient, XuiClientError

_log = logging.getLogger(__name__)

router = APIRouter()


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
async def _async_get_xui_client(db: Session) -> XuiClient | None:
    """Build a logged-in XuiClient from the cached XuiLink row, or None.

    Mirrors the helper in :mod:`panel.dashboard.router` and
    :mod:`panel.wizard.router`. Returns ``None`` when no credentials are
    stored or the stored credentials no longer log in (stale password,
    rotated CSRF key, panel restart).
    """
    link = db.get(XuiLink, {"id": 1})
    if link is None:
        return None
    creds = decrypt_creds(link.password_enc) if link.password_enc else None
    password = creds.get("password") if creds else None
    if not password:
        return None
    client = XuiClient(
        base_url=link.base_url,
        username=link.username,
        password=password,
    )
    try:
        await client.login()
    except Exception:  # noqa: BLE001  stale creds → None
        await client.aclose()
        return None
    return client


def _mask_secret(value: str) -> str:
    """Mask a secret for display: keep a short prefix + length hint."""
    if not value:
        return ""
    if len(value) <= 4:
        return "•" * len(value)
    return f"{value[:2]}{'•' * (len(value) - 4)}{value[-2:]}"


async def _cert_check(client: XuiClient) -> dict[str, Any]:
    """Best-effort TLS certificate check for the 3x-ui panel.

    Mirrors the legacy ``check_cert`` step: fetch the web cert/key paths from
    the panel API, then verify them with ``openssl`` (expiry, host match,
    key/cert pairing). The panel service runs unprivileged, so root-owned
    cert files may be unreadable — that is reported honestly as
    ``"not verified (unreadable)"`` rather than a hard failure, exactly like
    the legacy menu reported ``NOT VERIFIED`` without blocking the flow.
    """
    result: dict[str, Any] = {
        "checked": False,
        "verified": False,
        "cert_path": "",
        "key_path": "",
        "detail": "",
    }
    try:
        files = await client.get_web_cert_files()
    except XuiClientError as exc:
        result["detail"] = f"certificate API unavailable: {exc}"
        return result
    except Exception as exc:  # noqa: BLE001
        result["detail"] = f"certificate API error: {type(exc).__name__}: {exc}"
        return result

    cert = str(files.get("webCertFile") or "")
    key = str(files.get("webKeyFile") or "")
    result["cert_path"] = cert
    result["key_path"] = key
    if not cert or not key:
        result["detail"] = "panel did not report certificate/key paths"
        return result

    cert_path = Path(cert)
    key_path = Path(key)
    for label, p in (("certificate", cert_path), ("private key", key_path)):
        try:
            if not p.is_file():
                result["detail"] = f"{label} not found at {p}"
                return result
        except OSError as exc:
            result["detail"] = f"{label} at {p} not accessible ({type(exc).__name__})"
            return result
        try:
            with open(p, "rb") as fh:
                fh.read(64)
        except OSError as exc:
            result["detail"] = (
                f"{label} at {p} is not readable by the panel process "
                f"({type(exc).__name__})"
            )
            return result

    result["checked"] = True
    try:
        # Expiry + host match on the certificate.
        proc = subprocess.run(  # noqa: S603 — system binary, trusted args
            [
                "openssl", "x509", "-in", str(cert_path), "-noout",
                "-checkend", "86400", "-checkhost",
                client.base_url.split("://", 1)[-1].split("/", 1)[0].split(":")[0],
            ],
            capture_output=True,
            text=True,
            timeout=10.0,
            check=False,
        )
        if proc.returncode != 0:
            result["detail"] = (
                "certificate validation failed: "
                + (proc.stderr.strip() or "openssl rejected the certificate")
            )
            return result
        # Public key match between cert and key.
        cp = subprocess.run(  # noqa: S603
            ["openssl", "x509", "-in", str(cert_path), "-pubkey", "-noout"],
            capture_output=True, text=True, timeout=10.0, check=False,
        )
        kp = subprocess.run(  # noqa: S603
            ["openssl", "pkey", "-in", str(key_path), "-pubout"],
            capture_output=True, text=True, timeout=10.0, check=False,
        )
        if cp.returncode != 0 or kp.returncode != 0:
            result["detail"] = "could not extract public keys for comparison"
            return result
        if cp.stdout != kp.stdout:
            result["detail"] = "certificate and private key do not match"
            return result
    except (OSError, subprocess.SubprocessError) as exc:
        result["detail"] = f"openssl check failed: {type(exc).__name__}: {exc}"
        return result

    result["verified"] = True
    result["detail"] = "certificate and key verified"
    return result


# ---------------------------------------------------------------------------
# Body schemas
# ---------------------------------------------------------------------------
class XuiCredentialsBody(BaseModel):
    """``POST /api/dashboard/xui/credentials`` body.

    All three fields are supplied together. The login is verified against the
    3x-ui panel **before** anything is persisted, so a typo never overwrites
    the working stored credentials.
    """

    base_url: str = Field(..., description="3x-ui base URL (e.g. http://127.0.0.1:2053/)")
    username: str = Field(..., min_length=1)
    password: str = Field(..., min_length=1)


class XuiInboundBody(BaseModel):
    """``POST /api/dashboard/xui/inbounds`` body.

    The operator supplies a **complete** inbound JSON object (the same shape
    3x-ui's ``/panel/api/inbounds/add`` accepts). This is deliberately
    unconstrained: the legacy option-9 menu only added country clones, but
    the web panel lets the operator add *any* inbound they want (any
    protocol, any streamSettings, any remark) and delete it later.
    """

    inbound: dict[str, Any] = Field(
        ..., description="full inbound JSON object to POST to 3x-ui"
    )


class XuiXrayBody(BaseModel):
    """``POST /api/dashboard/xui/xray`` body.

    The operator supplies the full ``xraySetting`` template object. It is
    serialised and sent to 3x-ui's ``/panel/api/xray/update`` endpoint, which
    validates it through xray-core and hot-reloads the running core.
    """

    xray_setting: dict[str, Any] = Field(
        ..., description="full xraySetting template object"
    )


# ---------------------------------------------------------------------------
# Connection / certificate status
# ---------------------------------------------------------------------------
@router.get("/status", status_code=status.HTTP_200_OK)
async def xui_status(
    user: Annotated[dict, Depends(get_current_user)],
    db: Session = Depends(get_db),  # noqa: B008  FastAPI idiom
) -> dict[str, Any]:
    """Report the 3x-ui connection + certificate state.

    The legacy menu's "Recheck Connection and Certificate" step, as a read
    endpoint. Always returns 200 — a failed connection is reported in the
    ``connected`` / ``detail`` fields so the SPA can render the status
    badge without an error path.
    """
    link = db.get(XuiLink, {"id": 1})
    if link is None:
        return {
            "configured": False,
            "connected": False,
            "certificate": {"checked": False, "verified": False, "detail": "no credentials stored"},
            "base_url": "",
            "username": "",
            "detail": "no 3x-ui credentials stored — set them in the 3x-UI section",
        }

    client: XuiClient | None = None
    try:
        client = await _async_get_xui_client(db)
        if client is None:
            return {
                "configured": True,
                "connected": False,
                "certificate": {"checked": False, "verified": False, "detail": "login failed with stored credentials"},
                "base_url": link.base_url,
                "username": link.username,
                "detail": "could not log in with the stored credentials — update them",
            }
        inbounds = await client.list_inbounds()
        cert = await _cert_check(client)
        return {
            "configured": True,
            "connected": True,
            "certificate": cert,
            "base_url": link.base_url,
            "username": link.username,
            "inbound_count": len(inbounds),
            "detail": "3x-ui API connection OK",
        }
    except Exception as exc:  # noqa: BLE001  never 500 on a status probe
        _log.warning("xui_status probe failed: %s", exc)
        return {
            "configured": True,
            "connected": False,
            "certificate": {"checked": False, "verified": False, "detail": "probe failed"},
            "base_url": link.base_url,
            "username": link.username,
            "detail": f"connection check failed: {type(exc).__name__}: {exc}",
        }
    finally:
        if client is not None:
            with contextlib.suppress(Exception):
                await client.aclose()


# ---------------------------------------------------------------------------
# Credentials: view / update / delete
# ---------------------------------------------------------------------------
@router.get("/credentials", status_code=status.HTTP_200_OK)
def get_xui_credentials(
    user: Annotated[dict, Depends(get_current_user)],
    db: Session = Depends(get_db),  # noqa: B008  FastAPI idiom
) -> dict[str, Any]:
    """Return the stored 3x-ui credentials with the password masked."""
    link = db.get(XuiLink, {"id": 1})
    if link is None:
        return {"configured": False, "base_url": "", "username": "", "password_masked": ""}
    creds = decrypt_creds(link.password_enc) if link.password_enc else None
    password = creds.get("password", "") if creds else ""
    return {
        "configured": True,
        "base_url": link.base_url,
        "username": link.username,
        "password_masked": _mask_secret(password),
    }


@router.post("/credentials", status_code=status.HTTP_200_OK)
async def set_xui_credentials(
    body: XuiCredentialsBody,
    user: Annotated[dict, Depends(get_current_user)],
    db: Session = Depends(get_db),  # noqa: B008  FastAPI idiom
) -> dict[str, Any]:
    """Verify + store 3x-ui credentials (encrypted at rest).

    Verifies the login against the panel **before** persisting, so a bad
    entry never replaces working credentials. Mirrors the wizard's
    ``POST /xui-creds`` but is reachable any time from the dashboard.
    """
    try:
        client = XuiClient(body.base_url, body.username, body.password)
        await client.login()
        await client.aclose()
    except XuiClientError as exc:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"3x-ui login failed: {exc}",
        ) from exc
    except Exception as exc:  # noqa: BLE001
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail=f"3x-ui unreachable: {type(exc).__name__}: {exc}",
        ) from exc

    creds_token = encrypt_creds({"password": body.password})
    link = db.get(XuiLink, {"id": 1})
    if link is None:
        link = XuiLink(
            id=1, base_url=body.base_url, username=body.username, password_enc=creds_token
        )
        db.add(link)
    else:
        link.base_url = body.base_url
        link.username = body.username
        link.password_enc = creds_token
    db.commit()
    db.refresh(link)

    return {
        "configured": True,
        "base_url": link.base_url,
        "username": link.username,
        "password_masked": _mask_secret(body.password),
        "note": "3x-ui credentials updated",
    }


@router.delete("/credentials", status_code=status.HTTP_200_OK)
def delete_xui_credentials(
    user: Annotated[dict, Depends(get_current_user)],
    db: Session = Depends(get_db),  # noqa: B008  FastAPI idiom
) -> dict[str, Any]:
    """Delete the stored 3x-ui credentials (legacy "Delete Saved Credentials")."""
    link = db.get(XuiLink, {"id": 1})
    if link is None:
        return {"deleted": False, "note": "no credentials stored"}
    db.delete(link)
    db.commit()
    return {"deleted": True, "note": "3x-ui credentials deleted"}


# ---------------------------------------------------------------------------
# Inbounds: list / add arbitrary / delete
# ---------------------------------------------------------------------------
@router.get("/inbounds", status_code=status.HTTP_200_OK)
async def list_xui_inbounds(
    user: Annotated[dict, Depends(get_current_user)],
    db: Session = Depends(get_db),  # noqa: B008  FastAPI idiom
) -> dict[str, Any]:
    """List every 3x-ui inbound with a compact projection.

    Returns the same ``{id, port, protocol, remark, tag, enabled}`` shape
    the wizard's ``GET /api/wizard/inbounds`` uses, so the dashboard's
    inbound table can render both country clones and operator-added
    inbounds uniformly.
    """
    client = await _async_get_xui_client(db)
    if client is None:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="no cached 3x-ui creds — set them in the 3x-UI section first",
        )
    try:
        raw = await client.list_inbounds()
        items = []
        for ib in raw:
            if not isinstance(ib, dict):
                continue
            items.append(
                {
                    "id": int(ib.get("id") or 0),
                    "port": int(ib.get("port") or 0),
                    "protocol": str(ib.get("protocol") or ""),
                    "remark": str(ib.get("remark") or ""),
                    "tag": str(ib.get("tag") or ""),
                    "enabled": bool(ib.get("enable", True)),
                }
            )
        items.sort(key=lambda i: i["id"])
        return {"inbounds": items, "count": len(items)}
    finally:
        with contextlib.suppress(Exception):
            await client.aclose()


@router.post("/inbounds", status_code=status.HTTP_200_OK)
async def add_xui_inbound(
    body: XuiInboundBody,
    user: Annotated[dict, Depends(get_current_user)],
    db: Session = Depends(get_db),  # noqa: B008  FastAPI idiom
) -> dict[str, Any]:
    """Add an arbitrary inbound to the 3x-ui panel.

    The operator supplies the full inbound JSON object; it is POSTed
    verbatim to 3x-ui's ``/panel/api/inbounds/add``. No protocol
    restriction — VLESS, VMess, Trojan, Shadowsocks, anything 3x-ui
    accepts. This is the web-panel equivalent of the legacy menu's
    "Add Countries to 3x-ui", generalised to any inbound the operator
    wants.
    """
    client = await _async_get_xui_client(db)
    if client is None:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="no cached 3x-ui creds — set them in the 3x-UI section first",
        )
    try:
        obj = await client.add_inbound(body.inbound)
        inbound_id = obj.get("id") if isinstance(obj, dict) else None
        return {
            "success": True,
            "inbound_id": int(inbound_id) if inbound_id is not None else None,
            "inbound": obj,
            "note": "inbound added to 3x-ui",
        }
    except XuiClientError as exc:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail=f"3x-ui rejected the inbound: {exc}",
        ) from exc
    finally:
        with contextlib.suppress(Exception):
            await client.aclose()


@router.delete("/inbounds/{inbound_id}", status_code=status.HTTP_200_OK)
async def delete_xui_inbound(
    inbound_id: int,
    user: Annotated[dict, Depends(get_current_user)],
    db: Session = Depends(get_db),  # noqa: B008  FastAPI idiom
) -> dict[str, Any]:
    """Delete an inbound from the 3x-ui panel by id.

    Deletes the inbound and, if it is one of this panel's own country
    clones (a ``CloneRecord`` row references it), also removes that
    row and strips the country's Xray outbound + routing rule — so a
    delete from this surface leaves the panel's own state consistent
    instead of orphaning a routing rule pointing at a dead inbound.
    """
    client = await _async_get_xui_client(db)
    if client is None:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="no cached 3x-ui creds — set them in the 3x-UI section first",
        )

    summary: dict[str, Any] = {
        "inbound_id": inbound_id,
        "deleted": False,
        "error": None,
        "was_managed_clone": False,
        "clone_record_removed": False,
        "xray_routing_removed": False,
    }
    try:
        try:
            await client.delete_inbound(inbound_id)
            summary["deleted"] = True
        except XuiClientError as exc:
            summary["error"] = str(exc)
            raise HTTPException(
                status_code=status.HTTP_502_BAD_GATEWAY,
                detail=f"3x-ui rejected the delete: {exc}",
            ) from exc

        # If this inbound was one of our country clones, clean up our own
        # state so the dashboard stays consistent.
        from ..models import CloneRecord

        clone = (
            db.query(CloneRecord)
            .filter(CloneRecord.inbound_id == inbound_id)
            .first()
        )
        if clone is not None:
            summary["was_managed_clone"] = True
            code = clone.country_code
            db.delete(clone)
            db.commit()
            summary["clone_record_removed"] = True
            try:
                from .xray_routing import remove_country_binding

                ok, _err = await remove_country_binding(client, code)
                summary["xray_routing_removed"] = ok
            except Exception as exc:  # noqa: BLE001  best-effort cleanup
                _log.warning(
                    "delete_xui_inbound routing cleanup for %s failed: %s", code, exc
                )
    finally:
        with contextlib.suppress(Exception):
            await client.aclose()
    return summary


# ---------------------------------------------------------------------------
# Xray template: view / update
# ---------------------------------------------------------------------------
@router.get("/xray", status_code=status.HTTP_200_OK)
async def get_xui_xray(
    user: Annotated[dict, Depends(get_current_user)],
    db: Session = Depends(get_db),  # noqa: B008  FastAPI idiom
) -> dict[str, Any]:
    """Return the 3x-ui Xray template as a pretty-printed JSON string."""
    client = await _async_get_xui_client(db)
    if client is None:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="no cached 3x-ui creds — set them in the 3x-UI section first",
        )
    try:
        setting = await client.get_xray_setting()
        template = setting.get("xraySetting")
        if template is None:
            return {"xray_setting": "{}", "detail": "panel returned no xraySetting"}
        if isinstance(template, str):
            return {"xray_setting": template, "detail": ""}
        return {
            "xray_setting": json.dumps(template, indent=2, ensure_ascii=False),
            "detail": "",
        }
    except XuiClientError as exc:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail=f"3x-ui xray settings unavailable: {exc}",
        ) from exc
    finally:
        with contextlib.suppress(Exception):
            await client.aclose()


@router.post("/xray", status_code=status.HTTP_200_OK)
async def set_xui_xray(
    body: XuiXrayBody,
    user: Annotated[dict, Depends(get_current_user)],
    db: Session = Depends(get_db),  # noqa: B008  FastAPI idiom
) -> dict[str, Any]:
    """Update the 3x-ui Xray template (validated + hot-reloaded by 3x-ui)."""
    client = await _async_get_xui_client(db)
    if client is None:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="no cached 3x-ui creds — set them in the 3x-UI section first",
        )
    try:
        await client.update_xray_setting(json.dumps(body.xray_setting, indent=2))
        return {"success": True, "note": "xray template updated and reloaded"}
    except XuiClientError as exc:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail=f"3x-ui rejected the xray template: {exc}",
        ) from exc
    finally:
        with contextlib.suppress(Exception):
            await client.aclose()
