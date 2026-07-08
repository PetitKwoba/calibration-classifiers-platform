FROM node:22.21.0-alpine3.22 AS dependencies
WORKDIR /app
COPY frontend/package.json ./
RUN npm install --no-audit --no-fund

FROM dependencies AS test
COPY frontend/ ./
RUN npm run test

FROM dependencies AS build
COPY frontend/ ./
RUN npm run build

FROM nginxinc/nginx-unprivileged:1.28.0-alpine3.21 AS runtime
COPY docker/nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=build /app/dist /usr/share/nginx/html
EXPOSE 8080
HEALTHCHECK --interval=10s --timeout=3s --retries=5 \
  CMD wget -qO- http://127.0.0.1:8080/healthz || exit 1
