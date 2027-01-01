# Copyright (C) 2027 chayanutTh
# SPDX-License-Identifier: GPL-3.0-only
FROM python:3.13-alpine
RUN adduser -D -H -u 10001 relay && mkdir /data && chown relay /data
COPY relay.py /app/relay.py
USER relay
ENV PYTHONDONTWRITEBYTECODE=1
VOLUME /data
EXPOSE 8080
HEALTHCHECK --interval=60s --timeout=6s --start-period=10s CMD ["python", "/app/relay.py", "health"]
ENTRYPOINT ["python", "/app/relay.py"]
CMD ["serve"]
