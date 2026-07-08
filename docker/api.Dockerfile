FROM debian:12.10-slim

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
       sbcl curl ca-certificates libssl3 \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app
COPY docker/quicklisp-install.lisp /tmp/quicklisp-install.lisp
RUN curl --fail --silent --show-error \
      https://beta.quicklisp.org/quicklisp.lisp \
      --output /tmp/quicklisp.lisp \
    && sbcl --noinform --disable-debugger \
      --script /tmp/quicklisp-install.lisp \
    && rm -f /tmp/quicklisp.lisp /tmp/quicklisp-install.lisp

COPY . /app
ENV CALIBRATION_STORAGE=/data/
ENV HOME=/tmp
RUN groupadd --gid 10001 calibration \
    && useradd --uid 10001 --gid calibration --no-create-home calibration \
    && mkdir -p /data \
    && chown -R calibration:calibration /data /app
USER calibration
EXPOSE 8080
HEALTHCHECK --interval=10s --timeout=4s --retries=8 \
  CMD curl --fail --silent http://127.0.0.1:8080/api/v1/health || exit 1

CMD ["sbcl", "--noinform", "--disable-debugger", "--script", "scripts/run-server.lisp"]
