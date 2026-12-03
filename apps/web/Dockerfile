FROM node:22-alpine AS deps

WORKDIR /app

COPY package.json package-lock.json* ./

RUN npm ci

FROM node:22-alpine AS builder

WORKDIR /app

ARG MINIO_PUBLIC_ENDPOINT
ARG NEXT_PUBLIC_MEDIA_ORIGIN
ARG NEXT_PUBLIC_MAP_STYLE_URL
ARG NEXT_PUBLIC_MAP_ORIGINS
ARG NEXT_PUBLIC_SUPPORT_EMAIL
ENV MINIO_PUBLIC_ENDPOINT=${MINIO_PUBLIC_ENDPOINT}
ENV NEXT_PUBLIC_MEDIA_ORIGIN=${NEXT_PUBLIC_MEDIA_ORIGIN}
ENV NEXT_PUBLIC_MAP_STYLE_URL=${NEXT_PUBLIC_MAP_STYLE_URL}
ENV NEXT_PUBLIC_MAP_ORIGINS=${NEXT_PUBLIC_MAP_ORIGINS}
ENV NEXT_PUBLIC_SUPPORT_EMAIL=${NEXT_PUBLIC_SUPPORT_EMAIL}

COPY --from=deps /app/node_modules ./node_modules
COPY . .

# webpack's persistent cache (.next/cache) is kept in a BuildKit cache mount:
# the next build on the same builder recompiles only what changed, and the
# cache stays out of the image layer, which made the layer slow to export.
# The id is explicit because the CI builder is shared with other repositories,
# and a mount without one is keyed by its path alone.
RUN --mount=type=cache,id=palee-web-next-cache,target=/app/.next/cache npm run build && npm run check:browsers

FROM node:22-alpine AS runner

WORKDIR /app

ENV NODE_ENV=production
ENV PORT=3000
ARG MINIO_PUBLIC_ENDPOINT
ARG NEXT_PUBLIC_MEDIA_ORIGIN
ARG NEXT_PUBLIC_MAP_STYLE_URL
ARG NEXT_PUBLIC_MAP_ORIGINS
ENV MINIO_PUBLIC_ENDPOINT=${MINIO_PUBLIC_ENDPOINT}
ENV NEXT_PUBLIC_MEDIA_ORIGIN=${NEXT_PUBLIC_MEDIA_ORIGIN}
ENV NEXT_PUBLIC_MAP_STYLE_URL=${NEXT_PUBLIC_MAP_STYLE_URL}
ENV NEXT_PUBLIC_MAP_ORIGINS=${NEXT_PUBLIC_MAP_ORIGINS}

COPY --from=builder /app/.next/standalone ./
COPY --from=builder /app/.next/static ./.next/static
COPY --from=builder /app/public ./public

CMD ["node", "server.js"]
