# Runtime Modes: On-Demand vs Always-On

## On-Demand (recommended default for manual sessions)
- Keep DroidClaw server stopped until needed.
- Skill runs `droidclaw_service.sh ensure` before control commands.
- Pros: less resource use, simpler local footprint.
- Cons: Android device reconnect delay after startup.

Use when:
- You trigger jobs manually.
- You do not need continuous monitoring.

## Always-On (recommended for continuous automation)
- Start DroidClaw server once and leave it running.
- Android device remains connected to the same server URL.
- Pros: immediate control, stable long-running workflows.
- Cons: continuous CPU/RAM/network usage.

Use when:
- You want low-latency actions.
- You run recurring automations or frequent goals.

## Practical Guidance
- If unsure, start with On-Demand and switch to Always-On later.
- Keep OpenClaw and DroidClaw on the same host or same tailnet for lower failure rate.
- For self-host, use private tailnet URLs for Android server URL when possible.
