# syntax=docker/dockerfile:1

# ---------- Stage 1: deps ----------
# Install only production dependencies from the lockfile. Dev tools (eslint)
# stay out of the image. Today there are no runtime deps, but the stage keeps
# the pattern ready for when there are.
FROM node:22-alpine AS deps
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --omit=dev --ignore-scripts


# ---------- Stage 2: runtime ----------
FROM node:22-alpine AS runtime
ENV NODE_ENV=production
WORKDIR /app

COPY --from=deps /app/node_modules ./node_modules
COPY package.json ./
COPY src ./src

# The node image ships a non-root user called `node` (uid 1000).
USER node
EXPOSE 3000

# Run node directly (not `npm start`) so node is PID 1 and gets SIGTERM.
CMD ["node", "src/server.js"]
