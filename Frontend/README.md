# SwiftShip Frontend (Container)

The Angular 19 frontend, built into a small container image and served by nginx.

## How the image is built
- **Stage 1 (builder):** `node:22-alpine` installs the dependencies and builds the Angular app.
- **Stage 2 (runtime):** `nginx-unprivileged:1.27-alpine` serves the built files. Node and the source code are not in the final image.
- nginx runs as a non-root user and listens on a port above 1024.

## Settings (environment variables)
| Variable | Default | What it does |
|---|---|---|
| `PORT` | `8080` | Port nginx listens on inside the container |
| `BACKEND_URL` | `http://backend:8080` | Where `/api` requests are forwarded |

The browser calls `/api/...` on the same address as the page, and nginx forwards it to `BACKEND_URL`. Unknown URLs (for example `/admin/orders`) fall back to `index.html`, so the Angular router works on reload.

## Build
```bash
podman build --format docker -t swiftship-frontend:latest ./Frontend
```

## Run
The backend container must be running first, on the same network.
```bash
podman run -d --name swiftship-frontend --network swiftship-net \
  -p 8080:8080 -e BACKEND_URL=http://swiftship-backend:8080 \
  swiftship-frontend:latest
```
To use another port: `-e PORT=3000 -p 3000:3000`.

## Test
- `podman ps` shows the container as `Up`.
- Open http://localhost:8080 and log in.
- `curl http://localhost:8080/api/health` returns the backend's health message.

## Docker Hub
```bash
podman login docker.io
podman tag swiftship-frontend:latest docker.io/itovan/swiftship-frontend:1.0.0
podman tag swiftship-frontend:latest docker.io/itovan/swiftship-frontend:latest
podman push docker.io/itovan/swiftship-frontend:1.0.0
podman push docker.io/itovan/swiftship-frontend:latest
```
Image: `docker.io/itovan/swiftship-frontend:latest`

## Troubleshooting
- **502 on /api:** the backend isn't running, or `BACKEND_URL` doesn't match its container name.
- **Container exits at start:** run `podman logs swiftship-frontend`. A bad `ENV` line or nginx config error shows up there.
- **Can't use port 80 with rootless Podman:** use a port above 1024, as above.
