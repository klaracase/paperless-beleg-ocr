"""Tests for post-consume env hook, backfill CLI, shell wrapper, and Docker Compose YAML."""

from __future__ import annotations

import json
import os
import stat
import subprocess
from pathlib import Path

import pytest
import yaml

from paperless_beleg_ocr import __version__
from paperless_beleg_ocr.cli import main

from .fixtures import (
    SAMPLE_RECHNUNG,
    MockLlamaTransport,
    MockPaperlessTransport,
    make_png_bytes,
)

PROJECT_DIR = Path(__file__).resolve().parent.parent


def _doc(doc_id: int, tags: list[int] | None = None) -> dict[str, object]:
    return {
        "id": doc_id,
        "title": "",
        "correspondent": None,
        "document_type": None,
        "created": "",
        "tags": list(tags or []),
        "custom_fields": [],
    }


def test_post_consume_reads_env_and_local_source_path(
    tmp_path: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    local_img = tmp_path / "consumed_invoice.png"
    local_img.write_bytes(make_png_bytes())

    pl_transport = MockPaperlessTransport(documents={42: _doc(42)})
    ocr_transport = MockLlamaTransport(responses=[json.dumps(SAMPLE_RECHNUNG)])

    exit_code = main(
        ["--post-consume"],
        environ={
            "PAPERLESS_TOKEN": "tok",
            "PAPERLESS_URL": "https://paperless.example.invalid",
            "BELEG_OCR_PAPERLESS_URL": "http://127.0.0.1:8000",
            "BELEG_OCR_URL": "http://beleg-ocr:8080/v1",
            "DOCUMENT_ID": "42",
            "DOCUMENT_SOURCE_PATH": str(local_img),
        },
        paperless_transport=pl_transport,
        ocr_transport=ocr_transport,
    )
    assert exit_code == 0
    captured = capsys.readouterr()
    assert "doc=42 updated: type=rechnung status=verified" in captured.out
    # Local file was read directly; download endpoint was NOT needed
    assert not any("/download/" in r.url for r in pl_transport.requests)


def test_post_consume_gracefully_survives_unreachable_llama_server(
    capsys: pytest.CaptureFixture[str],
) -> None:
    pl_transport = MockPaperlessTransport(documents={42: _doc(42)})
    ocr_transport = MockLlamaTransport(connection_error="Connection refused")

    exit_code = main(
        ["--post-consume"],
        environ={"PAPERLESS_TOKEN": "tok", "DOCUMENT_ID": "42"},
        paperless_transport=pl_transport,
        ocr_transport=ocr_transport,
    )
    assert exit_code == 0
    assert "non-fatal" in capsys.readouterr().err

    strict_code = main(
        ["--post-consume", "--fail-on-error"],
        environ={"PAPERLESS_TOKEN": "tok", "DOCUMENT_ID": "42"},
        paperless_transport=pl_transport,
        ocr_transport=ocr_transport,
    )
    assert strict_code == 1


def test_cli_doc_id_dry_run_emits_crisp_json_without_writes(
    capsys: pytest.CaptureFixture[str],
) -> None:
    pl_transport = MockPaperlessTransport(documents={5: _doc(5)})
    ocr_transport = MockLlamaTransport(responses=[json.dumps(SAMPLE_RECHNUNG)])

    exit_code = main(
        ["--doc-id", "5", "--dry-run"],
        environ={"PAPERLESS_TOKEN": "tok"},
        paperless_transport=pl_transport,
        ocr_transport=ocr_transport,
    )
    assert exit_code == 0
    payload = json.loads(capsys.readouterr().out)
    assert payload["document_id"] == 5
    assert payload["action"] == "dry_run"
    assert payload["verification"]["status"] == "verified"
    assert payload["planned_entities"]["custom_fields"]["Bruttobetrag"] == "EUR3079.63"
    assert not any(r.method in {"POST", "PATCH"} for r in pl_transport.requests)


def test_cli_backfill_filters_by_tag_and_skips_done(capsys: pytest.CaptureFixture[str]) -> None:
    pl_transport = MockPaperlessTransport(
        documents={
            1: _doc(1, tags=[10]),
            2: _doc(2, tags=[10, 20]),
            3: _doc(3, tags=[]),
        },
        tags=[
            {"id": 10, "name": "inbox"},
            {"id": 20, "name": "beleg-ocr:done"},
        ],
        page_size=1,
    )
    ocr_transport = MockLlamaTransport(responses=[json.dumps(SAMPLE_RECHNUNG)])

    exit_code = main(
        ["--backfill", "--tag", "inbox", "--json"],
        environ={"PAPERLESS_TOKEN": "tok"},
        paperless_transport=pl_transport,
        ocr_transport=ocr_transport,
    )
    assert exit_code == 0
    results = json.loads(capsys.readouterr().out)
    assert [r["document_id"] for r in results] == [1, 2]
    assert results[0]["action"] == "updated"
    assert results[1]["action"] == "skipped"
    assert len(ocr_transport.requests) == 1


def test_post_consume_shell_wrapper_exits_zero_without_breaking_paperless() -> None:
    script = PROJECT_DIR / "post_consume.sh"
    assert script.is_file()

    # Missing DOCUMENT_ID -> clean skip, exit 0
    proc_missing = subprocess.run(
        ["bash", str(script)],
        env={"PATH": "/usr/bin:/bin"},
        capture_output=True,
        text=True,
        check=False,
    )
    assert proc_missing.returncode == 0
    assert "DOCUMENT_ID" in proc_missing.stderr

    # Positional $1 fallback without PAPERLESS_TOKEN -> clean skip, exit 0
    proc_no_tok = subprocess.run(
        ["bash", str(script), "42"],
        env={"PATH": "/usr/bin:/bin"},
        capture_output=True,
        text=True,
        check=False,
    )
    assert proc_no_tok.returncode == 0
    assert "PAPERLESS_TOKEN" in proc_no_tok.stderr


def test_docker_compose_override_yaml_is_valid_and_private_by_default() -> None:
    compose_path = PROJECT_DIR / "docker-compose.override.yml"
    data = yaml.safe_load(compose_path.read_text(encoding="utf-8"))

    assert "services" in data
    assert "beleg-ocr-init" in data["services"]
    assert "beleg-ocr" in data["services"]
    assert "webserver" in data["services"]
    assert "beleg_ocr_cache" in data["volumes"]
    assert "beleg_ocr_scripts" in data["volumes"]

    init_svc = data["services"]["beleg-ocr-init"]
    assert "ghcr.io/klaracase/paperless-beleg-ocr:v0.1.0" in init_svc["image"]
    assert init_svc["command"] == ["install", "/scripts"]
    assert init_svc["restart"] == "no"
    assert "beleg_ocr_scripts:/scripts" in init_svc["volumes"]

    ocr_svc = data["services"]["beleg-ocr"]
    assert ocr_svc["image"] == "ghcr.io/ggml-org/llama.cpp:server"
    assert "ports" not in ocr_svc  # internal Docker network only by default
    assert ocr_svc["environment"]["LLAMA_CACHE"] == "/root/.cache/llama.cpp"
    assert "healthcheck" in ocr_svc
    cmd_str = " ".join(str(x) for x in ocr_svc["command"])
    assert "--hf-repo" in cmd_str
    assert "klaracase/beleg-ocr-0.8b:Q4_K_M" in cmd_str
    assert "--reasoning-budget 0" in cmd_str

    web_svc = data["services"]["webserver"]
    assert (
        web_svc["depends_on"]["beleg-ocr-init"]["condition"] == "service_completed_successfully"
    )
    assert web_svc["depends_on"]["beleg-ocr"]["condition"] == "service_started"
    assert (
        "beleg_ocr_scripts:/usr/src/paperless/scripts/beleg-ocr:ro" in web_svc["volumes"]
    )
    assert (
        web_svc["environment"]["PAPERLESS_POST_CONSUME_SCRIPT"]
        == "/usr/src/paperless/scripts/beleg-ocr/post_consume.sh"
    )
    assert (
        web_svc["environment"]["BELEG_OCR_PAPERLESS_URL"]
        == "${BELEG_OCR_PAPERLESS_URL:-http://127.0.0.1:8000}"
    )
    assert "PAPERLESS_URL" not in web_svc["environment"]


def test_docker_compose_demo_yaml_is_self_contained_and_localhost_only() -> None:
    demo_path = PROJECT_DIR / "docker-compose.demo.yml"
    data = yaml.safe_load(demo_path.read_text(encoding="utf-8"))

    for svc in ("broker", "beleg-ocr-init", "beleg-ocr", "webserver"):
        assert svc in data["services"]

    web_svc = data["services"]["webserver"]
    assert web_svc["ports"] == ["127.0.0.1:${PAPERLESS_PORT:-8000}:8000"]
    assert "PAPERLESS_URL" not in web_svc["environment"]
    assert "BELEG_OCR_PAPERLESS_URL" in web_svc["environment"]
    assert "ports" not in data["services"]["beleg-ocr"]


def test_cli_version_flag_outputs_package_version(capsys: pytest.CaptureFixture[str]) -> None:
    with pytest.raises(SystemExit) as exc_info:
        main(["--version"])
    assert exc_info.value.code == 0
    assert capsys.readouterr().out.strip() == f"paperless-beleg-ocr {__version__}"


def test_docker_entrypoint_install_mode_and_cli_mode(tmp_path: Path) -> None:
    entrypoint = PROJECT_DIR / "docker-entrypoint.sh"
    assert entrypoint.is_file()

    target_dir = tmp_path / "scripts"
    env = dict(os.environ)
    env["BELEG_OCR_SRC_DIR"] = str(PROJECT_DIR)

    # First install
    proc = subprocess.run(
        ["bash", str(entrypoint), "install", str(target_dir)],
        env=env,
        capture_output=True,
        text=True,
        check=False,
    )
    assert proc.returncode == 0, proc.stderr
    assert f"v{__version__}" in proc.stdout

    hook = target_dir / "post_consume.sh"
    pkg_init = target_dir / "paperless_beleg_ocr" / "__init__.py"
    assert hook.is_file()
    assert pkg_init.is_file()
    assert stat.S_IMODE(hook.stat().st_mode) == 0o755
    assert stat.S_IMODE(pkg_init.stat().st_mode) == 0o644
    assert not (target_dir / "paperless_beleg_ocr" / "__pycache__").exists()

    # Installed package is runnable via PYTHONPATH with zero pip install
    check_proc = subprocess.run(
        ["python3", "-m", "paperless_beleg_ocr", "--version"],
        env={"PATH": env["PATH"], "PYTHONPATH": str(target_dir)},
        capture_output=True,
        text=True,
        check=False,
    )
    assert check_proc.returncode == 0, check_proc.stderr
    assert check_proc.stdout.strip() == f"paperless-beleg-ocr {__version__}"

    # Idempotent second install replaces cleanly
    proc_again = subprocess.run(
        ["bash", str(entrypoint), "install", str(target_dir)],
        env=env,
        capture_output=True,
        text=True,
        check=False,
    )
    assert proc_again.returncode == 0, proc_again.stderr
    assert hook.is_file()

    # CLI mode passes args through to python3 -m paperless_beleg_ocr
    cli_proc = subprocess.run(
        ["bash", str(entrypoint), "--version"],
        env=env,
        capture_output=True,
        text=True,
        check=False,
    )
    assert cli_proc.returncode == 0, cli_proc.stderr
    assert cli_proc.stdout.strip() == f"paperless-beleg-ocr {__version__}"


def test_setup_script_is_idempotent_and_preserves_existing_env_and_override(
    tmp_path: Path,
) -> None:
    setup_script = PROJECT_DIR / "setup.sh"
    assert setup_script.is_file()

    # Case 1: standard Paperless dir without prior override
    stack_dir = tmp_path / "stack1"
    stack_dir.mkdir()
    (stack_dir / "docker-compose.yml").write_text("services:\n  webserver:\n    image: test\n")
    (stack_dir / ".env").write_text("PAPERLESS_URL=https://docs.example.org\nEXISTING_KEY=keep\n")

    env = {"PATH": os.environ["PATH"], "PAPERLESS_TOKEN": "tok-abc-123"}
    proc1 = subprocess.run(
        ["bash", str(setup_script), "--dir", str(stack_dir), "--non-interactive"],
        env=env,
        capture_output=True,
        text=True,
        check=False,
    )
    assert proc1.returncode == 0, proc1.stderr
    assert "tok-abc-123" not in proc1.stdout  # never echo secret token
    assert (stack_dir / "docker-compose.override.yml").is_file()
    env_text = (stack_dir / ".env").read_text(encoding="utf-8")
    assert "PAPERLESS_URL=https://docs.example.org" in env_text
    assert "EXISTING_KEY=keep" in env_text
    assert "PAPERLESS_TOKEN=tok-abc-123" in env_text

    # Re-run is idempotent and does not duplicate PAPERLESS_TOKEN
    proc2 = subprocess.run(
        ["bash", str(setup_script), "--dir", str(stack_dir), "--non-interactive"],
        env=env,
        capture_output=True,
        text=True,
        check=False,
    )
    assert proc2.returncode == 0, proc2.stderr
    assert (stack_dir / ".env").read_text(encoding="utf-8").count("PAPERLESS_TOKEN=") == 1

    # Case 2: existing unrelated docker-compose.override.yml is NOT clobbered
    stack2 = tmp_path / "stack2"
    stack2.mkdir()
    (stack2 / "compose.yml").write_text("services:\n  webserver:\n    image: test\n")
    (stack2 / "docker-compose.override.yml").write_text("# user custom override\n")

    proc3 = subprocess.run(
        ["bash", str(setup_script), "--dir", str(stack2), "--non-interactive"],
        env={"PATH": os.environ["PATH"]},
        capture_output=True,
        text=True,
        check=False,
    )
    assert proc3.returncode == 0, proc3.stderr
    assert (stack2 / "docker-compose.override.yml").read_text(encoding="utf-8") == (
        "# user custom override\n"
    )
    assert (stack2 / "docker-compose.beleg-ocr.yml").is_file()
    assert "docker-compose.beleg-ocr.yml" in proc3.stdout
