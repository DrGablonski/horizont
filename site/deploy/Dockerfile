# Baut die Website aus dem öffentlichen Repository (Blume braucht Node >= 22.19).
FROM node:22-bookworm-slim
RUN apt-get update \
	&& apt-get install -y --no-install-recommends git ca-certificates \
	&& rm -rf /var/lib/apt/lists/* \
	&& npm install -g bun@1
COPY update.sh /update.sh
CMD ["sh", "/update.sh"]
