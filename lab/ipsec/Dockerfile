FROM debian:12-slim
RUN apt-get update && apt-get install -y --no-install-recommends strongswan iproute2 iputils-ping && rm -rf /var/lib/apt/lists/* \
 && printf 'charon {\n filelog {\n  stdout {\n   default = 1\n   flush_line = yes\n   cfg = 2\n  }\n }\n}\n' > /etc/strongswan.d/log.conf
