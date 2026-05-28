# syntax=docker/dockerfile:1

############################
# Stage 1 - dependencies
############################
FROM node:24-alpine AS deps

WORKDIR /app

# Copia apenas os manifests para aproveitar o cache de camadas:
# o npm ci só roda de novo quando package*.json mudam.
COPY package.json package-lock.json ./

# Instala SOMENTE dependências de produção, de forma reproduzível (npm ci).
RUN npm ci --omit=dev --no-audit --no-fund && npm cache clean --force

############################
# Stage 2 - runtime
############################
FROM node:24-alpine AS runtime

# dumb-init = PID 1 leve: encaminha sinais (SIGTERM) e reapa zumbis.
RUN apk add --no-cache dumb-init

ENV NODE_ENV=production \
    APP_PORT=3000

WORKDIR /app

# Traz só o que é necessário para rodar (sem cache de npm, sem devDeps).
COPY --chown=node:node --from=deps /app/node_modules ./node_modules
COPY --chown=node:node package.json ./
COPY --chown=node:node src ./src
COPY --chown=node:node public ./public

# Roda como usuário sem privilégios (uid 1000 já existe na imagem node).
USER node

EXPOSE 3000

# Healthcheck nativo do container: o Docker passa a saber se a app está saudável.
HEALTHCHECK --interval=15s --timeout=5s --start-period=40s --retries=5 \
  CMD node -e "fetch('http://127.0.0.1:'+(process.env.APP_PORT||3000)+'/health').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))"

ENTRYPOINT ["dumb-init", "--"]
CMD ["node", "src/server.js"]
