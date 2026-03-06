# Repository Guidelines

## Project Structure & Module Organization
This repository is intentionally small and focused on API compatibility checks.

- `smoke_codex.sh`: OpenAI/Codex-compatible smoke test (`/v1/models`, `/v1/responses`, stream).
- `smoke_claude.sh`: Claude-compatible smoke test (`/v1/messages`, stream, token count).
- `README.md`: Usage examples and environment-specific notes (Azure, Ollama, local routers).

Keep new scripts at the repository root unless a clear module split is needed.

## Build, Test, and Development Commands
No build step is required. Run scripts directly:

```bash
./smoke_codex.sh --help
./smoke_claude.sh --help
BASE_URL=http://127.0.0.1:11434 API_KEY=ollama MODEL=qwen2.5-coder:14b ./smoke_codex.sh
BASE_URL=http://127.0.0.1:3456 API_KEY=sk-123456 MODEL=claude-sonnet-4.6 ./smoke_claude.sh
```

Use environment variables instead of hardcoding endpoint URLs, keys, or model names.

## Coding Style & Naming Conventions
Scripts are Bash and should stay POSIX-leaning where practical.

- Use `set -u` (and `set -e` only when validated for existing flow).
- Prefer small helper functions (`pass`, `fail`, `info`, `usage`) over repeated logic.
- Use uppercase for configurable env vars (`BASE_URL`, `API_KEY`, `MODEL`).
- Keep output messages stable and grep-friendly (`PASS -`, `FAIL -`, `INFO -`).

## Testing Guidelines
Testing is script-based rather than framework-based.

- Validate every script change by running at least one local smoke test.
- For endpoint compatibility changes, test both non-stream and stream paths.
- If behavior differs by provider (for example missing `/v1/models`), classify as `INFO` when appropriate instead of forcing failure.

## Commit & Pull Request Guidelines
This repository is Git-initialized. Follow these conventions:

- Use concise, imperative commit messages (example: `Update Claude smoke test error handling`).
- Keep each commit scoped to one concern (logic change, docs update, or refactor).
- PRs should include: tested endpoints, exact command(s) run, and before/after output summary.

Example initial workflow:

```bash
git add AGENTS.md README.md smoke_codex.sh smoke_claude.sh
git commit -m "Add smoke test scripts and contributor guidelines"
```

## Security & Configuration Tips
Never commit real API keys or internal endpoint details. Use placeholder values in docs (`<azure-key>`, `sk-xxx`) and pass secrets via environment variables at runtime.
