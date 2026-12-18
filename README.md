# paperless-beleg-ocr

[![CI](https://github.com/klaracase/paperless-beleg-ocr/actions/workflows/ci.yml/badge.svg)](https://github.com/klaracase/paperless-beleg-ocr/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/klaracase/paperless-beleg-ocr)](https://github.com/klaracase/paperless-beleg-ocr/releases)
[![GHCR](https://img.shields.io/badge/ghcr.io-paperless--beleg--ocr-blue?logo=docker)](https://github.com/klaracase/paperless-beleg-ocr/pkgs/container/paperless-beleg-ocr)
[![License: MIT](https://img.shields.io/badge/license-MIT-green.svg)](LICENSE)
[![Hugging Face](https://img.shields.io/badge/Hugging%20Face-klaracase%2Fbeleg--ocr--0.8b-yellow)](https://huggingface.co/klaracase/beleg-ocr-0.8b)

100% local, offline German accounting OCR for **Paperless-ngx**, powered by [`klaracase/beleg-ocr-0.8b`](https://huggingface.co/klaracase/beleg-ocr-0.8b) (Apache-2.0, `711 MiB` total weights, CPU-only, ~1.5 GB RAM). Keep complete data sovereignty with zero document uploads, zero cloud APIs, and `0.00 EUR/page`.

Every German invoice (*Eingangsrechnung*), bank statement (*Kontoauszug* with `S`/`H` debit-credit markers), hospitality receipt (*Kassenbon* / *Bewirtungsbeleg* with handwritten tip), and DATEV payroll slip (*Lohnabrechnung*) is extracted locally into strict accounting JSON, verified for arithmetic and ISO 13616 Mod-97 IBAN consistency, and written non-destructively into native Paperless-ngx metadata, custom fields, tags, and structured notes. Non-booking documents (`doc_type: "other"`) abstain cleanly without inventing totals.

**Deutsch:** Diese MIT-lizenzierte Integration bindet das 100% offline laufende Open-Weights-Modell [`klaracase/beleg-ocr-0.8b`](https://huggingface.co/klaracase/beleg-ocr-0.8b) (`711 MiB`, Apache-2.0, CPU-only, volle Datensouveränität ohne Cloud-Uploads, `0,00 EUR/Seite`) direkt in Paperless-ngx ein. Über das Multi-Arch-GHCR-Image (`linux/amd64`, `linux/arm64`) läuft die Installation ohne `git clone` und ohne `pip install` im Paperless-Container. Rechnungen, Kontoauszüge (`S`/`H`), Kassenbons/Bewirtungsbelege und Lohnabrechnungen werden lokal ausgelesen, rechnerisch sowie per IBAN-Mod-97 geprüft und nicht-destruktiv in native Paperless-Felder, benutzerdefinierte Felder, Tags und Notizen geschrieben.

Want a quick look at the raw model before deploying? An optional desktop browser WebAssembly preview is available at [demo.klaracase.de/ocr](https://demo.klaracase.de/ocr).

## Fastest Zero-Clone Install (GHCR / Docker Compose / Portainer / Unraid / Synology)

No `git clone` and no `pip install` inside Paperless-ngx required. The init container `ghcr.io/klaracase/paperless-beleg-ocr:v0.1.0` populates a shared `beleg_ocr_scripts` volume with `post_consume.sh` and the stdlib-only Python package, mounts it read-only into your `webserver`, and exits immediately.

Prerequisites: an existing Paperless-ngx Docker Compose stack (with the standard `webserver` service) and a Paperless API token (`Profile -> My Profile -> Auth Token` in the Paperless web UI).

1. Download [`docker-compose.override.yml`](docker-compose.override.yml) into your existing Paperless-ngx Compose directory:

```bash
curl -fsSLO https://raw.githubusercontent.com/klaracase/paperless-beleg-ocr/v0.1.0/docker-compose.override.yml
```

2. Add your `PAPERLESS_TOKEN` to `.env` in that same directory (leave your existing `PAPERLESS_URL` untouched; this integration uses `BELEG_OCR_PAPERLESS_URL` internally so Paperless CSRF checks and external links are never affected):

```dotenv
PAPERLESS_TOKEN=your-paperless-api-token
```

3. Start the sidecar and reload `webserver`:

```bash
docker compose up -d
```

On first start, `beleg-ocr-init` installs the hook into the `beleg_ocr_scripts` volume and `beleg-ocr` downloads `klaracase/beleg-ocr-0.8b:Q4_K_M` (`711 MiB` total including `mmproj`) once into the persistent `beleg_ocr_cache` volume. Subsequent restarts load from disk in a few seconds with zero internet access required.

4. Watch `beleg-ocr` become healthy, then drop a German invoice or receipt into your Paperless `consume/` folder:

```bash
docker compose logs -f beleg-ocr webserver
```

**Portainer, Unraid, and Synology Container Manager:** Copy the `beleg-ocr-init` and `beleg-ocr` services, the `beleg_ocr_scripts` volume mount and environment variables on `webserver`, and the `beleg_ocr_cache` / `beleg_ocr_scripts` volumes directly from [`docker-compose.override.yml`](docker-compose.override.yml) into your stack editor. If you prefer a standalone archive without git, download `paperless-beleg-ocr-v0.1.0.tar.gz` and `SHA256SUMS.txt` from the [GitHub Releases](https://github.com/klaracase/paperless-beleg-ocr/releases) page.

## One-Command Interactive Setup (`setup.sh`)

Inside your existing Paperless-ngx Docker Compose folder, you can run the idempotent helper script. It checks for your Compose file, fetches `docker-compose.override.yml` without clobbering an existing unrelated override (writing `docker-compose.beleg-ocr.yml` instead if needed), safely appends `PAPERLESS_TOKEN` to `.env` without modifying existing keys, and prints the exact `docker compose` command to run:

```bash
curl -fsSL https://raw.githubusercontent.com/klaracase/paperless-beleg-ocr/v0.1.0/setup.sh -o setup.sh
chmod +x setup.sh
./setup.sh
```

## 2-Minute Standalone Sandbox (`docker-compose.demo.yml`)

Evaluate the full Paperless-ngx + `klaracase/beleg-ocr-0.8b` pipeline locally on `http://127.0.0.1:8000` without touching your production Paperless instance:

```bash
curl -fsSLO https://raw.githubusercontent.com/klaracase/paperless-beleg-ocr/v0.1.0/docker-compose.demo.yml
docker compose -f docker-compose.demo.yml up -d

# Generate a Paperless API token for the demo admin user:
TOKEN="$(docker compose -f docker-compose.demo.yml exec -T webserver python3 manage.py drf_create_token admin | awk '{print $NF}')"
PAPERLESS_TOKEN="${TOKEN}" docker compose -f docker-compose.demo.yml up -d
```

Open `http://127.0.0.1:8000` (default demo login: `admin` / `demo-paperless-local`), wait until `docker compose -f docker-compose.demo.yml logs -f beleg-ocr` reports ready, and upload a German invoice or receipt (or drop it into `./demo-consume/`). Clean up the entire sandbox afterwards with:

```bash
docker compose -f docker-compose.demo.yml down -v
```

## Backfill Existing Archives via GHCR CLI

The exact same container image (`ghcr.io/klaracase/paperless-beleg-ocr:v0.1.0`) also works as a standalone backfill CLI (it includes `poppler-utils` and `Pillow` for PDF and image rendering).

Run a dry-run preview first against your Docker Compose network (replace `<compose_network>` with your Paperless Compose network from `docker network ls`):

```bash
docker run --rm --network <compose_network> \
  -e PAPERLESS_TOKEN="your-paperless-api-token" \
  -e BELEG_OCR_PAPERLESS_URL="http://webserver:8000" \
  -e BELEG_OCR_URL="http://beleg-ocr:8080/v1" \
  ghcr.io/klaracase/paperless-beleg-ocr:v0.1.0 \
  --backfill --tag inbox --limit 5 --dry-run
```

Or invoke it directly inside your running Paperless `webserver` container using the mounted scripts volume:

```bash
docker compose exec webserver env PYTHONPATH=/usr/src/paperless/scripts/beleg-ocr \
  python3 -m paperless_beleg_ocr --backfill --tag inbox --limit 5 --dry-run
```

Remove `--dry-run` when the planned JSON payload looks right. To process a single document or overwrite Paperless's filename-derived title/date:

```bash
docker compose exec webserver env PYTHONPATH=/usr/src/paperless/scripts/beleg-ocr \
  python3 -m paperless_beleg_ocr --doc-id 42 --force --overwrite
```

## Bare-Metal Quickstart (Linux / macOS)

You can run `llama-server` and `paperless-beleg-ocr` completely outside Docker:

1. Start `llama-server` locally (downloads both `Q4_K_M` weights and `mmproj` automatically):

```bash
brew install llama.cpp  # macOS; or use prebuilt binaries from ggml-org/llama.cpp releases
llama-server -hf klaracase/beleg-ocr-0.8b:Q4_K_M --host 127.0.0.1 --port 8080 --ctx-size 8192 --reasoning-budget 0 --parallel 1
```

2. Download and unpack a release tarball (or clone this repo) and install the CLI (add `[pdf]` for `pypdfium2` + `Pillow` if `pdftoppm` is not installed):

```bash
tar -xzf paperless-beleg-ocr-v0.1.0.tar.gz
cd paperless-beleg-ocr-v0.1.0
python3 -m venv .venv
source .venv/bin/activate
pip install -e ".[pdf]"
```

3. Preview and backfill documents:

```bash
export BELEG_OCR_PAPERLESS_URL="http://127.0.0.1:8000"
export PAPERLESS_TOKEN="your-paperless-api-token"
export BELEG_OCR_URL="http://127.0.0.1:8080/v1"

paperless-beleg-ocr --version
paperless-beleg-ocr --doc-id 42 --dry-run
paperless-beleg-ocr --backfill --tag inbox
```

For bare-metal Paperless-ngx installations, point `PAPERLESS_POST_CONSUME_SCRIPT` in `paperless.conf` directly to `/path/to/paperless-beleg-ocr/post_consume.sh`.

## Architecture

```text
                       (100% local Docker / host network, zero cloud uploads)

  beleg-ocr-init (GHCR) ---- installs post_consume.sh & modules once ----> [beleg_ocr_scripts volume]
                                                                                     | (mounted :ro)
  New PDF / Scan                                                                     v
        |
        v
+----------------------------------+       POST /v1/chat/completions       +---------------------------------+
| Paperless-ngx (webserver)        | ------------------------------------> | llama-server (beleg-ocr)        |
|  - runs built-in OCR & archive   |  chat_template_kwargs:                |  - klaracase/beleg-ocr-0.8b     |
|  - triggers post_consume.sh      |    {"enable_thinking": false}         |  - Q4_K_M + mmproj (711 MiB)    |
|  - renders pages (pdftoppm/PIL)  | <------------------------------------ |  - --reasoning-budget 0         |
+----------------------------------+        strict accounting JSON         |  - CPU-only, internal net only  |
        |                                                                  +---------------------------------+
        | 1. Validate schema & merge multi-page PDFs
        | 2. Deterministic checks: net + VAT == gross, S/H balance, IBAN Mod-97
        | 3. PATCH /api/documents/{id}/ + POST /api/documents/{id}/notes/
        v
  Native Paperless fields (date, correspondent, document type, monetary/string custom fields, tags, note)
```

Key design choices:

- **Zero pip installs inside Paperless-ngx Docker:** `paperless_beleg_ocr` uses only the Python 3.10+ standard library at runtime and uses the `pdftoppm` (`poppler-utils`) and `Pillow` packages that already ship inside `ghcr.io/paperless-ngx/paperless-ngx`.
- **Zero CSRF collision:** Uses `BELEG_OCR_PAPERLESS_URL` (default `http://127.0.0.1:8000` inside `webserver`) so Paperless-ngx's own external `PAPERLESS_URL` setting is never modified.
- **Non-destructive and idempotent:** Existing titles, correspondents, document types, created dates, user tags, and user custom fields are never overwritten unless `--overwrite` (`BELEG_OCR_OVERWRITE=true`) is enabled. Documents already tagged `beleg-ocr:done` are skipped unless `--force` is passed.
- **Full-text search stays intact:** Extracted summaries and raw JSON are appended via `POST /api/documents/{id}/notes/`, leaving Paperless's existing full-text OCR content untouched.
- **Never blocks consumption:** If `beleg-ocr` is still downloading weights on first boot or temporarily offline, `post_consume.sh` logs a clear warning to Paperless task logs and exits `0` so document ingestion never fails.

## Paperless-ngx Fields Populated

All extracted fields match the official [`klaracase/beleg-ocr-0.8b` JSON schema](https://huggingface.co/klaracase/beleg-ocr-0.8b/blob/main/schema.py) 1:1.

### Native Metadata & Tags

| Paperless Field | Source by Document Class | Overwrite Behavior |
| :--- | :--- | :--- |
| **Created Date** (`created`) | `rechnung.issue_date`, `kontoauszug.period_end` (fallback `period_start`), `kassenbon.date`, `lohnabrechnung.payroll_month` (`YYYY-MM-01`), `other.date` | Only written when empty, unless `--overwrite` |
| **Correspondent** | `vendor_name` / `bank_name` / `merchant_name` / `employer_name` / `issuer_name` (case-insensitive match, auto-created if enabled) | Only written when empty, unless `--overwrite` |
| **Document Type** | `de`: `Rechnung`, `Kontoauszug`, `Kassenbon`, `Lohnabrechnung` (`en`: `Invoice`, `Bank Statement`, `Receipt`, `Payslip`). Untouched for `other`. | Only written when empty, unless `--overwrite` |
| **Title** | `<Correspondent> - <Type> - <Number>` (for example `Nordlicht Software GmbH - Rechnung - RE-2026-0142`) | Only written when empty, unless `--overwrite` |
| **Tags** | `beleg-ocr:done` plus `beleg-ocr:verified` or `beleg-ocr:check` (optional `beleg-ocr:<doc_type>` when `BELEG_OCR_DOC_CLASS_TAGS=true`) | Union with existing tags (never removes user tags) |
| **Note** (`POST /api/documents/{id}/notes/`) | Human-readable summary table (totals, VAT breakdown, IBAN, or bank `S`/`H` transactions) plus fenced raw JSON block | Appended cleanly; full-text index untouched |

### Native Paperless Custom Fields

Custom fields are matched case-insensitively and auto-created when `BELEG_OCR_CREATE_ENTITIES=true`:

| Custom Field (`de`) | Custom Field (`en`) | Paperless Type | Example Value | Populated On |
| :--- | :--- | :--- | :--- | :--- |
| `Bruttobetrag` | `Gross Amount` | `monetary` (`EUR`) | `EUR3079.63` | `rechnung`, `kassenbon` (with tip if Bewirtungsbeleg), `lohnabrechnung` (gross) |
| `Nettobetrag` | `Net Amount` | `monetary` (`EUR`) | `EUR2609.00` | `rechnung`, `kassenbon` (VAT net sum), `lohnabrechnung` (net payout) |
| `MwSt-Betrag` | `VAT Amount` | `monetary` (`EUR`) | `EUR470.63` | `rechnung`, `kassenbon` (VAT sum) |
| `Rechnungsnummer` | `Invoice Number` | `string` | `RE-2026-0142` | `rechnung`, `kassenbon` (`receipt_number`) |
| `IBAN` | `IBAN` | `string` | `DE89370400440532013000` | `rechnung`, `kontoauszug`, `lohnabrechnung` |
| `USt-IdNr.` | `VAT ID` | `string` | `DE123456789` | `rechnung` (`vendor_ust_id` / `vendor_steuernummer`), `kassenbon` (`tax_id`) |
| `Beleg-OCR Status` | `Beleg-OCR Status` | `string` | `verified` / `check` / `other` | All processed documents |

## Deterministic Accounting Verification

Before writing tags, `paperless_beleg_ocr` runs lightweight deterministic checks directly on the extracted integer cent values:

- **Invoices (`rechnung`):** `total_net_cents + total_vat_cents == total_gross_cents`, VAT breakdown row arithmetic and totals, line-item net totals, reverse-charge `total_vat_cents == 0`, and ISO 13616 Mod-97 `vendor_iban` checksum.
- **Bank statements (`kontoauszug`):** `opening_balance_cents + sum(signed S/H transactions) == closing_balance_cents` and ISO 13616 Mod-97 `iban` checksum.
- **Receipts & Bewirtungsbelege (`kassenbon`):** VAT breakdown gross sum, item sum, and `total_gross_cents + tip_cents == total_with_tip_cents` when tip is shown.
- **Payroll slips (`lohnabrechnung`):** earnings sum, tax sum, social security sum, `total_gross_cents - total_taxes_cents - total_social_cents == net_payout_cents`, and Mod-97 `employee_iban`.
- **Multi-page truncation guard:** If a PDF exceeds `BELEG_OCR_MAX_PAGES`, the document is flagged `beleg-ocr:check` so you know only the first N pages were processed.

Documents that pass every check receive `beleg-ocr:verified`; any discrepancy sets `beleg-ocr:check` and lists the exact mismatch inside the Paperless note.

> These are lightweight open sanity checks on image OCR output. For commercial ERP, DMS, and pre-accounting pipelines that require native ZUGFeRD / XRechnung EN 16931 XML parsing, born-digital PDF text grounding, and multi-pass verification without running an HTTP server, see **`klaracase Beleg OCR OEM SDK`**: [klaracase.de/modelle/beleg-ocr](https://klaracase.de/modelle/beleg-ocr).

## Environment Variable Reference

| Variable | Default | Description |
| :--- | :--- | :--- |
| `PAPERLESS_TOKEN` | *(required)* | Paperless-ngx REST API auth token. |
| `BELEG_OCR_IMAGE` | `ghcr.io/klaracase/paperless-beleg-ocr:v0.1.0` | GHCR image used by `beleg-ocr-init` in Docker Compose. |
| `BELEG_OCR_PAPERLESS_URL` | `http://127.0.0.1:8000` | Paperless-ngx base URL for API calls (takes precedence over `PAPERLESS_URL` so Paperless's own external CSRF URL is never touched). |
| `BELEG_OCR_URL` | `http://127.0.0.1:8080/v1` | OpenAI-compatible `llama-server` URL (`http://beleg-ocr:8080/v1` in Docker Compose). |
| `BELEG_OCR_HF_REPO` | `klaracase/beleg-ocr-0.8b:Q4_K_M` | Hugging Face GGUF repo + quant for Docker sidecar (`Q4_K_M` = 711 MiB; `Q8_0` = 977 MiB). |
| `BELEG_OCR_THREADS` | `4` | CPU threads passed to `llama-server --threads`. Tune to physical CPU cores. |
| `BELEG_OCR_CTX_SIZE` | `8192` | Context size passed to `llama-server --ctx-size` (covers image tokens + dense bank tables). |
| `BELEG_OCR_MODEL` | `beleg-ocr-0.8b` | Model name sent in `/v1/chat/completions` requests. |
| `BELEG_OCR_DRY_RUN` | `false` | If `true`, prints planned Paperless JSON updates without modifying Paperless. |
| `BELEG_OCR_OVERWRITE` | `false` | If `true`, replaces existing title, correspondent, document type, created date, and custom fields. |
| `BELEG_OCR_FORCE` | `false` | If `true`, re-processes documents already tagged `beleg-ocr:done`. |
| `BELEG_OCR_CREATE_ENTITIES` | `true` | Auto-create missing tags, correspondents, document types, and custom fields. |
| `BELEG_OCR_LOCALE` | `de` | Locale for document types, custom field names, and notes (`de` or `en`). |
| `BELEG_OCR_TAG_FILTER` | *(empty)* | Comma-separated tags; when set, only documents carrying at least one listed tag are processed. |
| `BELEG_OCR_DOC_CLASS_TAGS` | `false` | If `true`, also adds `beleg-ocr:rechnung`, `beleg-ocr:kontoauszug`, etc. |
| `BELEG_OCR_ADD_NOTE` | `true` | Post the human-readable summary table + raw JSON block as a Paperless note. |
| `BELEG_OCR_MAX_PAGES` | `5` | Maximum PDF/TIFF pages rendered and sent to `beleg-ocr-0.8b` per document. |
| `BELEG_OCR_DPI` | `180` | PDF rendering DPI (`150` to `200` is the accuracy/speed sweet spot). |
| `BELEG_OCR_MAX_IMAGE_EDGE` | `1600` | Caps the longest image edge in pixels before encoding to keep CPU latency fast. |
| `BELEG_OCR_TIMEOUT_SECONDS` | `180` | HTTP timeout per page sent to `llama-server`. |
| `BELEG_OCR_PROMPT_PATH` | *(bundled)* | Optional path to a custom `prompt.txt` override (defaults to the official prompt). |

## Privacy, Benchmarks, and Cost

- **100% offline data sovereignty:** After the one-time `711 MiB` model download from Hugging Face into `beleg_ocr_cache`, zero document bytes, metadata, or requests ever leave your host.
- **No public ports by default:** In `docker-compose.override.yml`, `beleg-ocr` listens only on the internal Docker Compose network.
- **Verified benchmark baseline:** On the held-out split (60 invoices, `de_02900` to `de_03022`, 0 overlapping documents with training) of [`keyvan-ai/belegbench`](https://huggingface.co/datasets/keyvan-ai/belegbench) (Apache-2.0), the standalone `klaracase/beleg-ocr-0.8b` (`Q4_K_M`, 711 MiB) model reaches `86.7%` (`52/60`) booking-ready JSON offline (measured with the integrated graphics of an AMD Ryzen 9 7940HS). Full reproducible scorers live in [`klaracase/beleg-ocr`](https://github.com/klaracase/beleg-ocr).
- **Cost:** `0.00 EUR/page` and `0` credits. No klaracase account or klaracase API token is required.

## What Was Tested

- **Automated CI (`pytest` + `ruff` + Docker smoke test):** Unit and mocked integration tests covering official `prompt.txt` SHA-256 parity, all 4 German accounting classes (`rechnung`, `kontoauszug`, `kassenbon` / *Bewirtungsbeleg*, `lohnabrechnung`) plus `other`, `chat_template_kwargs: {"enable_thinking": false}`, multi-page PDF rendering via `pdftoppm` and merging, deterministic arithmetic & IBAN Mod-97 checks, Paperless REST API pagination, custom field creation (`monetary` `EUR` + `string`), idempotency, overwrite protection, `--dry-run`, `--post-consume`, `--backfill`, `--version`, `post_consume.sh` exit-code safety, `docker-entrypoint.sh install`, `setup.sh`, and Compose YAML validation.
- **Container smoke test:** Verifies `docker build`, `--version`, and `install /out` permissions (`0755` on `post_consume.sh`, `0644` on Python modules) on every push and pull request.

Run the test suite locally:

```bash
pip install -e ".[dev]"
ruff check .
pytest -v
```

## Troubleshooting

| Symptom | Cause and Fix |
| :--- | :--- |
| `llama-server returned 503` in Paperless logs | First startup is still downloading the `711 MiB` weights from Hugging Face into `beleg_ocr_cache`. Check `docker compose logs -f beleg-ocr` until `/health` returns `200`, then run `--backfill` for any skipped documents. |
| `PAPERLESS_TOKEN is not set` | Generate a token in Paperless (`Profile -> My Profile -> Auth Token`), put it in `.env`, and recreate `webserver` (`docker compose up -d`). |
| `Permission denied` on `post_consume.sh` | Re-run `docker compose up -d beleg-ocr-init` (it sets `0755` on `post_consume.sh` and `0644` on Python modules automatically). On bare metal, run `chmod 0755 post_consume.sh`. |
| Paperless rejects web UI login with CSRF error | Make sure you did not overwrite Paperless's own `PAPERLESS_URL` with `http://127.0.0.1:8000`. Keep your external domain in `PAPERLESS_URL` and let `BELEG_OCR_PAPERLESS_URL=http://127.0.0.1:8000` handle internal hook calls. |
| Paperless did not replace title or date | By default `BELEG_OCR_OVERWRITE=false` preserves Paperless's filename-derived title and date. Set `BELEG_OCR_OVERWRITE=true` (or pass `--overwrite`) if you want extracted invoice dates and titles to replace defaults. |
| Document tagged `beleg-ocr:check` | Open the Paperless note on that document: the exact arithmetic discrepancy, invalid IBAN Mod-97 checksum, or page-limit truncation reason is listed under verification notes. |
| Slow CPU inference on a NAS or small VPS | Set `BELEG_OCR_THREADS` to your physical CPU core count (avoid hyperthread oversubscription), keep `BELEG_OCR_MAX_IMAGE_EDGE=1400` or `1600`, and keep `Q4_K_M` instead of `Q8_0`. |

## Links

- **Product & Commercial OEM SDK (ZUGFeRD/XRechnung, C-ABI/Rust/WASM):** [klaracase.de/modelle/beleg-ocr](https://klaracase.de/modelle/beleg-ocr)
- **Model weights & benchmarks on Hugging Face:** [huggingface.co/klaracase/beleg-ocr-0.8b](https://huggingface.co/klaracase/beleg-ocr-0.8b)
- **Model repository & reproducible benchmark scorers:** [github.com/klaracase/beleg-ocr](https://github.com/klaracase/beleg-ocr)
- **Optional desktop browser preview (WebAssembly, zero install):** [demo.klaracase.de/ocr](https://demo.klaracase.de/ocr)

## License

MIT. See [LICENSE](LICENSE). The `klaracase/beleg-ocr-0.8b` model weights and prompt specification are licensed under Apache-2.0.
