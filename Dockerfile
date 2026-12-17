FROM python:3.12-slim

LABEL org.opencontainers.image.title="paperless-beleg-ocr" \
      org.opencontainers.image.description="100% local, offline German accounting OCR for Paperless-ngx powered by klaracase/beleg-ocr-0.8b" \
      org.opencontainers.image.source="https://github.com/klaracase/paperless-beleg-ocr" \
      org.opencontainers.image.url="https://klaracase.de/modelle/beleg-ocr" \
      org.opencontainers.image.documentation="https://github.com/klaracase/paperless-beleg-ocr#readme" \
      org.opencontainers.image.vendor="klaracase" \
      org.opencontainers.image.licenses="MIT"

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    BELEG_OCR_SRC_DIR=/opt/paperless-beleg-ocr

# poppler-utils provides pdftoppm/pdfinfo for standalone PDF backfill;
# Pillow handles EXIF normalization, multi-frame TIFFs, and image resizing.
RUN apt-get update \
    && apt-get install -y --no-install-recommends poppler-utils \
    && rm -rf /var/lib/apt/lists/* \
    && pip install --no-cache-dir "pillow>=10.0,<13.0" \
    && groupadd --system --gid 10001 belegocr \
    && useradd --system --uid 10001 --gid belegocr --home-dir /nonexistent --shell /usr/sbin/nologin belegocr

WORKDIR /opt/paperless-beleg-ocr

COPY pyproject.toml README.md LICENSE ./
COPY post_consume.sh ./post_consume.sh
COPY paperless_beleg_ocr ./paperless_beleg_ocr
COPY docker-entrypoint.sh /usr/local/bin/docker-entrypoint.sh

RUN pip install --no-cache-dir --no-deps . \
    && find /opt/paperless-beleg-ocr/paperless_beleg_ocr -type d -exec chmod 0755 {} + \
    && find /opt/paperless-beleg-ocr/paperless_beleg_ocr -type f -exec chmod 0644 {} + \
    && chmod 0755 /opt/paperless-beleg-ocr/post_consume.sh /usr/local/bin/docker-entrypoint.sh \
    && rm -rf /opt/paperless-beleg-ocr/paperless_beleg_ocr/__pycache__ /opt/paperless-beleg-ocr/build /opt/paperless-beleg-ocr/*.egg-info

ENTRYPOINT ["/usr/local/bin/docker-entrypoint.sh"]
CMD ["--help"]
