# InvenTree's reverse proxy (Caddy) plus our side-by-side page: InvenTree left, assistant right.
FROM oven/bun:1.4.5 AS build
WORKDIR /src
COPY *.ts ./
RUN bun build shell.ts --format=esm --target=browser --outfile=/out/shell.js

FROM caddy:2.10.2-alpine
COPY Caddyfile /etc/caddy/Caddyfile
COPY index.html /srv/assistant/index.html
COPY --from=build /out/shell.js /srv/assistant/shell.js
