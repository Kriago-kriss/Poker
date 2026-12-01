# Образ для Render: готовый сервер и собранная игра (их собирает GitHub Actions).
FROM ubuntu:24.04
RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates \
 && rm -rf /var/lib/apt/lists/*
WORKDIR /app
COPY poker_server /app/poker_server
COPY web /app/web
ENV WEB_DIR=/app/web
EXPOSE 10000
CMD ["/app/poker_server"]
