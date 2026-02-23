# DroidClaw Integration Reference

## Topology
- Android app connects to DroidClaw server WebSocket endpoint: `<base>/ws/device`.
- Dashboard connects to `<base>/ws/dashboard`.
- OpenClaw should control DroidClaw through HTTP endpoints (`/devices`, `/goals`, `/goals/stop`) using internal auth headers.

## Auth Paths
- Android app auth: DroidClaw device API key from dashboard API Keys page.
- Dashboard auth: browser session token.
- Automation auth (best for OpenClaw):
  - `x-internal-secret: <INTERNAL_SECRET>`
  - `x-internal-user-id: <DROIDCLAW_USER_ID>`

## Self-Host Layout
- Server default port: `8080`.
- Web app default dev port: `5173`.
- Required DB: Postgres.

### Server env (`server/.env`)
```dotenv
DATABASE_URL="postgres://USER:PASS@HOST:5432/DB"
PORT=8080
CORS_ORIGIN="http://localhost:5173"
INTERNAL_SECRET="<long-random-secret>"
```

### Web env (`web/.env`)
```dotenv
DATABASE_URL="postgres://USER:PASS@HOST:5432/DB"
SERVER_URL="http://127.0.0.1:8080"
PUBLIC_SERVER_WS_URL="ws://127.0.0.1:8080"
INTERNAL_SECRET="<same-secret-as-server>"
```

### Bring-up
```bash
cd <droidclaw-repo>
bun install

# Web side DB schema push
bun run --cwd web db:push

# In terminal A
bun run --cwd server dev

# In terminal B
bun run --cwd web dev
```

## Tailscale Patterns
- If Android and host are on same tailnet, use:
  - `ws://<host-tailnet-ip-or-magicdns>:8080` as Android Server URL.
- If using public hosted tunnel, keep:
  - `wss://tunnel.droidclaw.ai`.
- Prefer private tailnet access for self-hosted control.

## OpenClaw Control API
- `GET /health` (no auth)
- `GET /devices` (internal auth)
- `POST /goals` with JSON:
```json
{"deviceId":"<id>","goal":"Open WhatsApp and send hello"}
```
- `POST /goals/stop` with JSON:
```json
{"deviceId":"<id>"}
```
- `GET /devices/:deviceId/sessions` (internal auth)
- `GET /devices/:deviceId/sessions/:sessionId/steps` (internal auth)

## Common Failure Signatures
- `401 unauthorized`: missing/invalid internal headers or wrong user id.
- `404 device not connected`: Android app not connected to matching server/user.
- `409 agent already running on this device`: stop previous run or wait.
- `No LLM provider configured`: configure provider in web dashboard Settings.

## Safety Guardrails
- Never expose `INTERNAL_SECRET` in logs or chats.
- Rotate `INTERNAL_SECRET` if leaked.
- Keep DroidClaw and OpenClaw on private network/Tailscale when possible.
- Use short, explicit goals to reduce unintended UI actions.
