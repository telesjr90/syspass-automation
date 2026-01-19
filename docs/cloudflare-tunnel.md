# Cloudflare Tunnel + Access for sysPass (Windows)

Publish sysPass securely without opening router ports. The app stays local on
`http://localhost:8080`, and Cloudflare Tunnel provides external HTTPS.

## Prerequisites

- `focalpointcoaching.com` is managed in Cloudflare DNS (nameservers on
  Cloudflare).
- Cloudflare Zero Trust is enabled.
- Admin access to create a Tunnel and Access policy.

## Steps (Windows)

1. Install `cloudflared`:

   - `winget install Cloudflare.cloudflared`

2. Authenticate to Cloudflare:

   - `cloudflared tunnel login`

3. Create a tunnel:

   - `cloudflared tunnel create syspass`

4. Route DNS to the tunnel:

   - `cloudflared tunnel route dns syspass syspass.focalpointcoaching.com`

5. Create the config file at `C:\Users\<USER>\.cloudflared\config.yml`:

```yaml
tunnel: <TUNNEL-UUID>
credentials-file: C:\Users\<USER>\.cloudflared\<TUNNEL-UUID>.json
ingress:
  - hostname: syspass.focalpointcoaching.com
    service: http://localhost:8080
  - service: http_status:404
```

6. Run the tunnel (testing):

   - `cloudflared tunnel run syspass`

7. Run as a Windows Service (recommended for always-on access):

   - In an elevated PowerShell: `cloudflared service install`
   - Start/stop via Services (services.msc) or `sc start cloudflared`

Do not commit the credentials JSON or config file with secrets.

## Cloudflare Access hardening

- Create an Access Application for `syspass.focalpointcoaching.com`.
- Allow only `focalpointcoaching.com` emails (or specific groups).
- Require MFA via your IdP (Google Workspace).

## Troubleshooting

- Verify sysPass locally: `http://localhost:8080`
- Verify tunnel status:
  - `cloudflared tunnel list`
  - `cloudflared tunnel info syspass`
- Common errors:
  - DNS is not in Cloudflare (nameservers not delegated).
  - Local service not reachable at `http://localhost:8080`.
  - Port 8080 already in use (check `netstat -ano | findstr :8080`).
  - Access policy blocking the request.

## Security notes

- Never expose the database port `3306`.
- Keep sysPass behind Cloudflare Access.
- Do not commit `C:\Users\<USER>\.cloudflared\<TUNNEL-UUID>.json`.
