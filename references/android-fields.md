# Android Field Mapping

## DroidClaw Android Onboarding Fields

### API Key
Use a DroidClaw device API key created from dashboard API Keys.
- Do not use OpenAI/Groq keys here.
- Expected prefix is typically `droidclaw_` when created through the dashboard.

### Server URL (sometimes shown as Link)
- Hosted default: `wss://tunnel.droidclaw.ai`
- Self-host local/Tailscale example: `ws://100.x.y.z:8080` or `ws://host.tailnet.ts.net:8080`
- Enter base URL only. Android app appends `/ws/device` automatically.

## Validation Steps
1. Save API key + Server URL on Android.
2. Grant permissions (accessibility, capture, overlay, battery exemption).
3. Connect.
4. Confirm device appears in dashboard Devices list.

## Fast Troubleshooting
- `auth_error Invalid API key`: wrong key or key belongs to another account.
- Connection loops/disconnects: wrong server URL scheme, blocked network, or server down.
- Device appears offline: app killed by battery optimization or permissions revoked.
