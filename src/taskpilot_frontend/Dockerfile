FROM node:22-alpine
RUN apk upgrade --no-cache && npm install --global npm@11.21.3
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci
COPY . .
EXPOSE 5173
CMD ["npm", "run", "dev", "--", "--host", "0.0.0.0"]
