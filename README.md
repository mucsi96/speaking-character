# speaking-character 🦜

A talking cartoon **pirate parrot** that hosts a kids' birthday **Schatzsuche**
(treasure hunt). Built with **react-three-fiber** + TypeScript on the front end
and a small **Node/Express** back end that proxies **ElevenLabs** German
text-to-speech. Designed to run full-screen on an **LG webOS smart TV** and be
driven by the remote's colored buttons.

## How the show works

1. **Start** (click or remote OK) → the parrot appears on its island.
2. Coco speaks a short German **lead-in** before each challenge — he sets the
   scene but **never explains the task itself**: the actual puzzle is printed on
   the challenge's **printable sheet**. Then a **code field** appears.
3. The kids solve the printed task, find its secret number in the real world and
   press it on the remote's **number buttons** — it's checked the instant they
   press it.
4. Right code → Coco **celebrates** and **navigates to the next challenge**.
   Wrong code → Coco **shakes his head** and they try again.
5. Repeats through all challenges until the treasure is found.

Each challenge scene has a single-digit `code` — hide the matching number as a
physical clue in your play area.

## Admin UI & live state

The server owns the script **and** the live show state (current phase + scene)
and persists both to a JSON file (`STATE_FILE`, default `./data/state.json`),
seeded on first run from [`server/src/scenes.ts`](server/src/scenes.ts).

Open **`/admin`** (e.g. http://localhost:5173/admin in dev) to:

- **Edit the script** on the fly — scene text, single-digit codes, and the
  random praise / "try again" lines — then **Save**.
- **Drive the screen** live — jump to any scene or set the phase (start screen,
  speaking, code entry, celebrate, reject, end).

Changes are pushed to every connected client over **Server-Sent Events**
(`GET /api/events`), so the TV display updates **without reloading**. Saving a
script also re-warms the TTS cache for the new lines in the background.

**Reload behaviour:** if the TV display is reloaded it always shows the
**Start / Weiter (resume)** screen first — a deliberate gate (the OK press is
also what unlocks audio in the TV browser). *Start* begins from scene 1;
*Weiter* resumes from the scene the server last saved. Only after that gesture
does the display follow the admin's live show-state changes.

State is read over `GET /api/state` (`{ script, show, rev }`); `GET /api/script`
is kept for backwards compatibility. The server still pre-renders all TTS on
startup (see below).

## Parent guide (`/script`)

The printable host's playbook — *"Coco & die 4 Schlösser"*, the bilingual
treasure-hunt guide (originally a hand-written static `script.html`) — is a
**dynamic page at `/script`** (e.g. http://localhost:5173/script in dev).

Its content lives as a **structured markdown directory** under
[`client/src/script/content/`](client/src/script/content):

```
content/
  index.md              # hero, top nav, footer
  sections/             # overview, secret codes, game flow, TV script, printables intro
  challenges/<id>/      # one folder per challenge (c1 … c13):
                        #   challenge.md  — Coco's lead-in + parent notes
                        #   <sheet>.md    — its printable cut-out(s)
```

The challenges are a **flat list** — there are no zone folders. The hunt's four
colored locks ride along as metadata on the challenge that **opens** each
(`lock:` — header + Coco's intro); a `break:` scene sits between locks. The kids
set each lock's dials digit by digit as they solve its challenges, so there is
no separate unlock scene — Coco's praise on the final digit is the celebration.
Coco's lead-in sets the scene but never poses the task; the puzzle lives
entirely on the challenge's printable sheet in the same folder.

Each file is YAML frontmatter (structured data) plus a markdown body (prose).
The files are bundled at build time (`import.meta.glob`) and rendered by React
components in [`client/src/script/`](client/src/script) that reuse the original
look & feel (see `script.css`). To change task text, codes, hints or printables,
edit the markdown — no component changes needed. The route is lazy-loaded, so
its bundle and parchment styles never reach the TV display or `/admin`.

## Project layout

```
client/   React + react-three-fiber app (Vite); /script renders the parent guide from client/src/script/content/
          client/Dockerfile + client/nginx/ build the static UI image (nginx)
server/   API-only Express server: everything public is under /api
scripts/  Deployment & local smoke-test helpers (deploy.sh, pod_up.sh, …)
test/     Local container smoke-test pod manifest
Dockerfile  API server image
```

The server serves **only `/api`** (`/api/state`, `/api/state/script`,
`/api/state/show`, `/api/events`, `/api/tts`, `/api/script`) plus `/health`,
`/healthz` and `/metrics` for in-cluster probes. It does not serve the UI. The
UI (`/`, `/admin`, `/script`, `/models/…` and the Vite assets) is a separate
static image. In dev and preview, Vite proxies `/api` to the server; in
Kubernetes the Gateway routes `/api` to the server and everything else to the
UI on the same host.

## Local development

```bash
cp .env.example .env        # add your ElevenLabs key + voice id
npm install                 # installs all workspaces
npm run dev                 # client on :5173, server on :3000 (proxied)
```

In dev the server runs in **ephemeral mode** (`EPHEMERAL_STATE=1`, set by its
`dev` script): it never reads or writes `data/state.json`, so the script is
always seeded fresh from the markdown content and a restart reflects the latest
edits. Runtime admin changes live only in memory. (Production — `npm start` —
persists to `STATE_FILE` as before.)

Open http://localhost:5173. Without ElevenLabs configured the visuals still
work; narration just won't play.

The parrot is a Blender model, [`client/public/models/coco.glb`](client/public/models),
loaded with `useGLTF`. Its `jaw_close` and `wings_down` shape keys are driven by
the narration amplitude for lip-sync and wing flapping (see
[`client/src/three/Parrot.tsx`](client/src/three/Parrot.tsx)). The island is
built from geometry primitives in [`client/src/three/`](client/src/three).

## ElevenLabs / voice

The server holds the API key (never the browser). Configure via env:

| Variable              | Purpose                                                  |
| --------------------- | -------------------------------------------------------- |
| `ELEVENLABS_API_KEY`  | Your API key (required)                                  |
| `ELEVENLABS_VOICE_ID` | A German-capable voice (required)                        |
| `ELEVENLABS_MODEL_ID` | `eleven_multilingual_v2` (default) or `eleven_flash_v2_5` |

Generated MP3s are cached on disk (`CACHE_DIR`) keyed by text+voice+model, so
each line is only synthesized once.

**Startup cache preheat.** ElevenLabs has noticeable latency the first time a
line is synthesized. To keep the live show smooth, the server pre-renders every
line it can speak (scene tasks plus the random correct/wrong reactions, see
`allSpeech` in [`server/src/scenes.ts`](server/src/scenes.ts)) **on startup** —
sequentially, so ElevenLabs isn't hammered — and logs progress to its console:

```
[precache] starting warm-up of 11 clip(s)
[precache] 1/11 generated: "Ahoi, ihr tapferen kleinen Piraten! Ich bin Käpten..."
...
[precache] finished: 11 total, 4 already cached, 7 generated, 0 failed
```

By the time the show runs, every line is a cache HIT with no ElevenLabs latency.
The warm-up runs in the background, so the server starts serving immediately; if
ElevenLabs isn't configured it's skipped with a log line.

## Production build & Docker

Run the production build locally (the server on :3000, the built client on
:4173 with `/api` proxied to the server):

```bash
npm run build
npm start                      # API server on :3000
npm run preview -w client      # → http://localhost:4173 (and /admin, /script)
```

There are two images:

```bash
# API server: listens on 8080, exposes /api, /health (probe) and /metrics.
docker build -t speaking-character .
docker run -p 8080:8080 --env-file .env speaking-character

# Static UI: nginx (unprivileged) on 8000, serves the built client.
docker build -f client/Dockerfile -t speaking-character-client .
docker run -p 8000:8000 speaking-character-client
```

The UI image serves real files only: `/` returns `index.html` and missing
paths return 404. In the cluster, the client-app chart's route rewrites page
loads such as `/admin` and `/script` to `/index.html`, and the node-app route
sends `/api` to the server. A direct request to `http://localhost:8000/admin`
returns 404, because there is no Gateway in front of the container.

### Local container smoke test

Builds both images and runs them as one pod with Podman. It waits until the
server's `/health` and the client's `/` answer, then checks that the server
no longer serves `/` but still serves `/api/state`, and that the client serves
`index.html` and the parrot model:

```bash
scripts/pod_up.sh     # build + run: server on :8080, client on :8000
scripts/pod_down.sh   # tear down
```

## Kubernetes

The app is deployed as two releases of the reusable
[k8s-helm-charts](https://github.com/mucsi96/k8s-helm-charts) on the same host:

| Release        | Chart                        | Image                                   | Routed paths                     |
| -------------- | ---------------------------- | --------------------------------------- | -------------------------------- |
| `party`        | `mucsi96/node-app` 28.0.0    | `<DOCKERHUB_USERNAME>/speaking-character`        | `PathPrefix /api` (no rewrite)   |
| `party-client` | `mucsi96/client-app` 30.0.0  | `<DOCKERHUB_USERNAME>/speaking-character-client` | everything else; page loads → `/index.html` |

The CI pipeline publishes both images to Docker Hub with the same version tag,
and [`scripts/deploy.sh`](scripts/deploy.sh) rolls them out:

```bash
scripts/deploy.sh
```

`deploy.sh` pulls the kubeconfig and runtime secrets from Azure Key Vault and
takes the latest published version tag. It runs `helm upgrade --install` for
the client (`party-client`) first, then for the server (`party`). The chart
versions are pinned in the script, so a new chart release cannot change a
deploy. Bump them on purpose. `/health`, `/healthz` and `/metrics` are not
under `/api`, so they are reachable only from inside the cluster. It expects
these environment variables (provided by the pipeline) and Key Vault secrets:

| Source        | Name                                         | Purpose                                  |
| ------------- | -------------------------------------------- | ---------------------------------------- |
| Env           | `AZURE_KEYVAULT_NAME`                         | Key Vault holding deploy config          |
| Env           | `DOCKERHUB_USERNAME`                          | Docker Hub namespace for both images     |
| Key Vault     | `k8s-config`                                  | Cluster kubeconfig                       |
| Key Vault     | `hostname`                                    | Public host for both HTTPRoutes          |
| Key Vault     | `api-client-id`                               | Azure workload-identity client id        |
| Key Vault     | `eleven-labs-api-key`                         | ElevenLabs API key (the voice id is set in `deploy.sh`) |

### Persistent audio cache

The ElevenLabs MP3 cache (`CACHE_DIR=/app/cache`) is backed by a
`PersistentVolumeClaim` so it survives redeploys and image upgrades — without it
every rollout would start with an empty cache and re-synthesize the whole show
against ElevenLabs on the next warm-up. `deploy.sh` provisions one claim via the
`node-app` chart's `persistentVolumeClaims` value (chart `>= 19.0.0`):

| Field              | Value             |
| ------------------ | ----------------- |
| `name`             | `party-pvc`       |
| `accessMode`       | `ReadWriteOnce`   |
| `volumeName`       | `party-app`       |
| `mountPath`        | `/app/cache`      |
| `storageClassName` | `""` (static)     |
| `storage`          | `1Gi`             |

The empty `storageClassName` plus `volumeName` statically bind the claim to the
pre-provisioned `party-app` PersistentVolume (no dynamic provisioning).

The whole flow (smoke test → publish both images → deploy) runs automatically on push
to `main` via [`.github/workflows/pipeline.yml`](.github/workflows/pipeline.yml).

Open the deployed host in the LG TV browser; press OK to start and use the
number buttons to enter each task's secret code.

## On the TV remote

**Enter/OK** starts the show (and restarts it at the end). Between scenes a
**number button (0–9)** enters the secret code, which the parrot checks the
moment it's pressed.

## Credits

- 3D model generation by **[Tripo AI](https://www.tripo3d.ai/)** — the textured
  parrot mesh was created from a colored reference image with its Image-to-3D
  workflow (see [`MODEL.md`](MODEL.md)).
- Voice synthesis by **ElevenLabs**.
