# Global Solution — Lunar Mission Control (Docker para Produção)

Painel de telemetria de uma base lunar (Node.js + MySQL + Redis + Nginx).
Este repositório entrega a **stack Docker preparada para produção**, partindo da
stack "de desenvolvimento" recebida do time.

O foco do trabalho está em **3 pontos**: `Dockerfile`, `docker-compose.yml` e **Segurança**.

---

## 1. Dockerfile — o que mudou

| Antes (dev) | Depois (produção) |
|---|---|
| `FROM node:latest` (não pinado, ~1.1 GB) | `FROM node:24-alpine` pinado (multi-stage) — **imagem ~242 MB em disco (≈60 MB comprimida)** |
| Estágio único | **Multi-stage** (`deps` instala só prod deps → `runtime` recebe só o necessário) |
| Roda como **root** | Roda como usuário **não-root** (`USER node`, uid 1000) |
| Sem `NODE_ENV` | `NODE_ENV=production` |
| Sem healthcheck | `HEALTHCHECK` nativo batendo em `/health` |
| `CMD ["npm","start"]` (npm como PID 1) | `dumb-init` como **PID 1** → encaminha `SIGTERM` e reapa zumbis |
| Build context inteiro copiado | `.dockerignore` enxuga o contexto (sem `node_modules`, `.git`, `.env`...) |

Evidência (não-root + tamanho): `evidencias/05-seguranca.txt`
```
uid=1000(node) gid=1000(node) groups=1000(node)
lunar-mission-control-app:1.0.0  242MB
```

---

## 2. docker-compose.yml — o que mudou

| Antes (dev) | Depois (produção) |
|---|---|
| Todas as imagens `:latest` | Imagens **pinadas**: `mysql:8.4`, `redis:7.4-alpine`, `nginx:1.27-alpine`, `busybox:1.36` |
| Senhas **hardcoded** no compose | Segredos via **`.env`** (`.env.example` versionado, `.env` no `.gitignore`) |
| `APP_ENV: development` | `NODE_ENV: production` |
| Portas 3306/6379/3000 **expostas no host** | Só **`nginx:80`** publicado; MySQL/Redis/app sem `ports` |
| Sem healthcheck / `depends_on` simples | **Healthchecks** + `depends_on: { condition: service_healthy / service_completed_successfully }` |
| Sem política de restart | `restart: unless-stopped` (one-shot `init-media` = `restart: "no"`) |
| Sem limites de recurso | **Limites de CPU/memória** por serviço (`deploy.resources`) |
| Sem rotação de log | `logging` json-file com `max-size`/`max-file` |
| **MySQL/Redis sem volume → dados efêmeros** | **Volumes nomeados** `lunar_mysql_data` e `lunar_redis_data` (Redis com AOF) |
| Rede `bridge` default única | **Redes segmentadas** `frontend` e `backend` (este último `internal: true`) |

### Volume e Network
- `lunar_media_data` — mídia persistente, semeada pelo `init-media` e servida pelo Nginx.
- `lunar_mysql_data` — **persistência do banco** (antes os dados sumiam ao recriar o container).
- `lunar_redis_data` — persistência AOF do cache.
- Rede **`backend`** (`internal`): MySQL, Redis e app — **sem rota de saída para a internet**.
- Rede **`frontend`**: Nginx e app — único ponto de entrada externo.

---

## 3. Segurança — o que mudou

- **Superfície de exposição mínima:** apenas a porta `80` (Nginx) é publicada. Banco e cache só existem na rede interna `backend`.
- **Princípio do menor privilégio:** app roda como `node` (não-root); `security_opt: no-new-privileges:true` em todos os serviços.
- **Imutabilidade:** container da app com `read_only: true` + `tmpfs:/tmp` (rootfs não pode ser alterado em runtime).
- **Segredos fora do código:** todas as senhas em `.env` (ignorado pelo Git).
- **Hardening no Nginx:** `server_tokens off`, header `X-Powered-By` ocultado (`proxy_hide_header`), headers de segurança (`X-Frame-Options`, `X-Content-Type-Options`, `Referrer-Policy`, `X-XSS-Protection`) e `gzip`.
- **Isolamento de rede:** `backend` é `internal` — MySQL/Redis não conseguem "ligar para casa".

Evidência (headers): `evidencias/06-http-headers.txt`
```
Server: nginx
X-Frame-Options: SAMEORIGIN
X-Content-Type-Options: nosniff
Referrer-Policy: no-referrer-when-downgrade
X-XSS-Protection: 1; mode=block
(sem X-Powered-By)   |   Content-Encoding: gzip
```

---

## Como subir a stack

```bash
cp .env.example .env        # ajuste as senhas em .env
docker compose up -d --build
```

Testes:
```bash
curl http://localhost/health | jq          # ou http://IP_PUBLICO_DA_EC2/health
curl http://localhost/api/status | jq
```

Acesse no navegador: `http://IP_PUBLICO_DA_EC2/`

> **Security Group da EC2:** liberar apenas a porta **80** (HTTP) e a **22** (SSH).
> As portas 3306/6379/3000 **não** devem ser abertas — os serviços não são expostos.

---

## Gestão dos containers

```bash
docker compose ps          # status + health
docker compose logs -f app # logs da aplicação
docker stats               # uso de CPU/memória vs. limites
docker compose down        # derruba (mantém volumes/dados)
docker compose down -v     # derruba e APAGA os volumes (zera o banco)
```

---

## Entregáveis / Evidências

Todas as evidências estão na pasta [`evidencias/`](evidencias/) (stack rodando, ambiente `production`).
Mapeamento direto com o que a GS pede:

| Entregável pedido na GS | Arquivo de evidência |
|---|---|
| Print do `docker compose ps` | [`01-compose-ps.txt`](evidencias/01-compose-ps.txt) — 4 serviços **healthy**, só `nginx` publica porta |
| Print do `docker stats` | [`03-stats.txt`](evidencias/03-stats.txt) — uso dentro dos limites definidos |
| Evidência do `curl /health` | [`02-health.txt`](evidencias/02-health.txt) — `status: healthy`, HTTP 200 |
| Acesso pelo navegador (`http://IP/`) | [`08-browser.png`](evidencias/08-browser.png) — render local (ver abaixo) |

Evidências complementares:

| Arquivo | Conteúdo |
|---|---|
| [`04-api-status.txt`](evidencias/04-api-status.txt) | `curl /api/status` + cache Redis `MISS → HIT` |
| [`05-seguranca.txt`](evidencias/05-seguranca.txt) | app não-root, portas, tamanho da imagem, redes (`backend internal=true`) |
| [`06-http-headers.txt`](evidencias/06-http-headers.txt) + [`06-home.html`](evidencias/06-home.html) | headers de segurança, gzip, página servida |
| [`07-scout-cves.txt`](evidencias/07-scout-cves.txt) | análise de vulnerabilidades — item plus |

### Resultado do `docker compose ps`
```
NAME          SERVICE   STATUS                    PORTS
lunar-app     app       Up (healthy)              3000/tcp
lunar-mysql   mysql     Up (healthy)
lunar-nginx   nginx     Up (healthy)              0.0.0.0:80->80/tcp
lunar-redis   redis     Up (healthy)
```

### Acesso pela aplicação no navegador
Render local da aplicação (telemetria populada do MySQL, cache Redis, `Ambiente: production`):

![Lunar Mission Control - render da aplicação](evidencias/08-browser.png)

> **Para a entrega final:** repita esse print acessando `http://IP_PUBLICO_DA_EC2/` na EC2
> e salve como `evidencias/09-browser-ec2.png` (depende do IP público da sua instância).

---

## Itens Plus (+)

### Vulnerabilidades / CVEs (Docker Scout)
Scan da imagem da app — antes/depois aplicando a recomendação de base image:

| Base image | Target (C/H/M/L) | Base (C/H/M/L) |
|---|---|---|
| `node:22-alpine` (antes) | 0 / **6** / 6 / 5 | 0 / **1** / 4 / 0 |
| `node:24-alpine` (depois) | 0 / **5** / 5 / 5 | 0 / **0** / 3 / 0 |

Subir a base para `node:24-alpine` zerou os **High do SO base**. Os 5 High restantes
estão em **dependências npm** (`path-to-regexp` via `express`, `picomatch`); a
remediação seria atualizar o `express` (escopo da aplicação, não da infra). Detalhes
completos em `evidencias/07-scout-cves.txt`.

```bash
docker scout quickview local://lunar-mission-control-app:1.0.0
docker scout cves --only-severity critical,high local://lunar-mission-control-app:1.0.0
```

### Image Registry (Amazon ECR)
Helper para publicar a imagem no ECR (único serviço AWS liberado além da EC2):
```bash
AWS_ACCOUNT_ID=123456789012 AWS_REGION=us-east-1 ECR_REPO=lunar-mission-control-app \
  ./scripts/push-ecr.sh
```

### Observabilidade
Healthchecks nativos em todos os containers, endpoints `/health` e `/ready`,
`docker stats` contra limites definidos e logs com rotação (`json-file`).

---

## Estrutura

```
.
├── Dockerfile              # multi-stage, alpine, non-root, healthcheck
├── docker-compose.yml      # produção: healthchecks, limites, redes, volumes
├── .env.example            # modelo (sem segredos)
├── .dockerignore
├── nginx/default.conf      # reverse proxy + hardening + gzip
├── scripts/push-ecr.sh     # publicação no ECR (plus)
├── evidencias/             # evidências da stack rodando
├── src/  public/  media/   # aplicação (entregue pronta)
└── package.json
```
