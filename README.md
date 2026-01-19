# sysPass Docker Setup (Windows)

This repo runs sysPass with Docker Desktop on Windows. The `docker-compose.yml`
file lives at the repo root, and the sysPass application files are persisted
under `sysPass/`.

## Running sysPass on Windows (Docker Desktop)

Open PowerShell in the repo root (the folder that contains
`docker-compose.yml`).

### Quickstart (local)

```powershell
docker compose up -d
```

Open the UI:

- `http://localhost:8081`

Stop sysPass (containers removed, data kept in volumes):

```powershell
docker compose down
```

### Public access (recommended)

- Use Cloudflare Tunnel + Cloudflare Access.
- Setup guide: `docs/cloudflare-tunnel.md`

### Notes

- Port mapping is pinned to `127.0.0.1:8081` so `docker compose ps` should
  always show `127.0.0.1:8081->80`. If you see random host ports, the compose
  file is not updated or a different project is running.
- Do not expose the database port `3306` on the host or router.

### Capture DB schema

Run the capture script:

```powershell
powershell -ExecutionPolicy Bypass -File scripts/capture-syspass-schema.ps1
```

Output is written to `docs/syspass-db-schema-capture.md`.

### Seed and verify structure (API)

Prereqs:

- sysPass is running and reachable (for example, `http://localhost:8081`).
- API access is enabled in sysPass.
- Create an API auth token in the sysPass UI (Admin -> Auth Tokens). The token
  must allow these actions: `client/search`, `client/create`,
  `category/search`, `category/create`, `userGroup/search`,
  `userGroup/create`.

Set env vars:

```powershell
$env:SYSPASS_API_URL = "http://localhost:8081/api.php"
$env:SYSPASS_AUTH_TOKEN = "<token>"
$env:SYSPASS_TOKEN_PASS = "<token password if required>"
```

Seed structure:

```powershell
powershell -ExecutionPolicy Bypass -File scripts/seed-syspass-structure.ps1
```

Verify structure:

```powershell
powershell -ExecutionPolicy Bypass -File scripts/verify-syspass-structure.ps1
```

Reports are written to:

- `docs/syspass-structure-seed-report.md`
- `docs/syspass-structure-verify.md`

Structure source: `config/syspass-structure.json`.

Note: Permissions are enforced primarily via User Groups and account
ownership/sharing, not by category nesting.

### Seed template accounts (optional)

Template accounts make the intended Client + Category + User Group structure
visible without storing real secrets. They use a placeholder password and must
be replaced with real credentials later.
Requires `SYSPASS_TOKEN_PASS` for account/create.

Config:

- `config/syspass-template-accounts.json`

Run (single template list):

```powershell
powershell -ExecutionPolicy Bypass -File scripts/seed-syspass-template-accounts.ps1
```

Run (matrix mode):

```powershell
powershell -ExecutionPolicy Bypass -File scripts/seed-syspass-template-accounts.ps1 -MatrixMode
```

Verify:

```powershell
powershell -ExecutionPolicy Bypass -File scripts/verify-syspass-template-accounts.ps1
```

Reports are written to:

- `docs/syspass-template-accounts-report.md`
- `docs/syspass-template-accounts-verify.md`

Note: Template accounts use a placeholder password (for example, `CHANGE_ME`)
and should be updated with real secrets after creation.

### Troubleshooting (Windows bind error)

If Docker reports `listen tcp4 127.0.0.1:8081: bind: An attempt was made to access a socket in a way forbidden by its access permissions`, the port may be in use or reserved.

Check whether the port is in use:

```powershell
netstat -ano | findstr :8081
tasklist /FI "PID eq <PID>"
```

Check excluded port ranges (reserved by Windows):

```powershell
netsh interface ipv4 show excludedportrange protocol=tcp
```

If the port is blocked or reserved, change the published port in
`docker-compose.yml` (for example, use `127.0.0.1:8082:80`) and recreate the
containers.

Where data lives:

- sysPass application files are in `sysPass/` (persisted in this repo).
- Runtime data is stored in Docker named volumes: `syspass-config`,
  `syspass-backup`, and `syspass-db`. On Windows these live inside the Docker
  Desktop VM. Use `docker volume ls`/`docker volume inspect` to locate them.

Updating safely:

1. Optional: back up the database and backups (they live in the named volumes).
2. If you need a different sysPass version, edit the image tag in
   `docker-compose.yml`.
3. Pull and recreate containers:

```powershell
docker compose pull
docker compose up -d
```
