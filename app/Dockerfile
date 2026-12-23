FROM node:22-alpine AS frontend
WORKDIR /build
COPY app/frontend/package*.json ./
RUN npm ci --no-audit --no-fund
COPY app/frontend/ ./
RUN npm run build

FROM python:3.12-slim
WORKDIR /srv/app
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1
COPY app/requirements.txt ./
RUN pip install --no-cache-dir -r requirements.txt
COPY database_design/ /srv/database_design/
COPY app/backend/ ./backend/
COPY app/seed_pg.py app/docker-entrypoint.sh ./
RUN chmod +x docker-entrypoint.sh
COPY --from=frontend /build/dist/ ./frontend/dist/
EXPOSE 8000
ENTRYPOINT ["./docker-entrypoint.sh"]
