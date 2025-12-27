# zap — Design & Implementation Plan

**zap** (zig automated push) is an internal CLI tool written in **Zig 0.15.2**.  
It is used to build and deploy Docker images defined in a Docker Compose file.

The tool is designed to work both in **CI** and as a **local developer utility**, prioritizing:
- correctness
- minimal CLI surface
- predictable behavior
- composability with Docker Compose v2

---

## 1. High-Level Goals

- Run from a project directory containing a Docker Compose **YAML** file.
- Normalize the compose configuration internally using Docker Compose v2.
- Parse the resolved config to determine:
  - which services to act on
  - how to build them
  - where to push them
- Support iterative development and future plan changes without architectural churn.

---

## 2. Core Behavior

### Compose Normalization
- zap **always** runs:
  ```
  docker compose -f <composefile> config --format json
  ```
- The JSON output is:
  - parsed **in-memory**
  - **not written to disk by default** (may contain env-expanded secrets)
- Future opt-in:
  - `--write-config <path>` to explicitly write the resolved JSON

---

## 3. CLI Interface

### Executable
```
zap
```

### Commands

#### `zap build [services...]`
- Builds and tags Docker images **locally**
- No registry login
- No push
- If no services are specified:
  - build all *buildable* services

#### `zap deploy [services...]`
- Build + tag + best-effort login + push
- If no services are specified:
  - deploy all *deployable* services

---

## 4. Global Flags

| Flag | Purpose |
|----|----|
| `--project-root <path>` | Root directory (default: cwd) |
| `--file <path>` | Explicit compose YAML file |
| `--verbose` | Print commands and stream output |
| `--dry-run` | Print plan and commands, perform no side effects |
| `--tag <tag>` | Override base image tag |
| `--additional-tag <tag>` | Repeatable extra tags |
| `--pull` | Pass `--pull` to docker build |
| `--no-cache` | Pass `--no-cache` to docker build |
| `--write-config <path>` | Write resolved compose JSON (opt-in only) |

---

## 5. Compose File Discovery

If `--file` is not provided, search in `project-root` in order:

1. `docker-compose.yml`
2. `docker-compose.yaml`
3. `compose.yml`
4. `compose.yaml`

If none found → error.

---

## 6. Compose Parsing (Minimal Model)

From the resolved JSON, zap only parses what it needs:

For each service:
- `image` (string)
- `build`
  - string → build context
  - object → context, dockerfile, target, args
- `labels`
  - object map **or**
  - list of `"key=value"` strings

No YAML parsing is done directly by zap.

---

## 7. zap Labels (Compose-Driven Behavior)

zap relies **entirely** on compose labels for deployment metadata.

### Required / Supported Labels

| Label | Meaning |
|----|----|
| `zap.target` | `aws`, `jfrog`, or `local` |
| `zap.deploy` | `"false"` opt-out of default selection |

### AWS
- `zap.aws.region` (required)

### JFrog
- Registry host must be:
  - embedded in `image`, **or**
  - provided via `zap.jfrog.registry`

> All label values should be quoted strings in YAML.

---

## 8. Service Selection Rules

### Buildable Service
A service is **buildable** if:
- it has `build`
- it has `image`
- `zap.deploy` is not `"false"`

### Deployable Service
A service is **deployable** if:
- it is buildable
- it has `zap.target`

### Defaults
- `zap build` → all buildable services
- `zap deploy` → all deployable services

If the user explicitly names a service that is not valid:
- print an error
- continue processing other services
- exit non-zero at end

---

## 9. Tagging Strategy

- Base tag:
  - `--tag` if provided
  - otherwise: `git rev-parse HEAD`
- Final tags:
  - base tag
  - plus all `--additional-tag` values (in order)

Build output is first tagged with a temporary local tag:
```
zap-tmp/<service>:<nonce>
```

Then re-tagged to:
```
<image>:<tag>
```

---

## 10. Build Execution

- Use Docker Buildx by default:
  ```
  docker buildx build --load ...
  ```
- Include:
  - `--pull` if requested
  - `--no-cache` if requested
  - `--build-arg` for compose args
  - `-f` dockerfile if specified
  - `--target` if specified

---

## 11. Deploy (Push) Execution

### Registry Resolution
- Registry host is derived from the image name:
  - `<host>/<repo>` → host
  - no host → local

### Login (Best Effort)
- **AWS**:
  ```
  aws ecr get-login-password --region <region> | \
    docker login --username AWS --password-stdin <registry>
  ```
- **JFrog**:
  - If env vars exist (`JFROG_USER` / `JFROG_TOKEN` or `ARTIFACTORY_*`):
    - attempt docker login
  - otherwise warn and continue
- **Local**:
  - no login

Login failure:
- warn
- continue to push

### Push
```
docker push <image>:<tag>
```

Push failure:
- record error
- continue to next service

---

## 12. Dry-Run Behavior

`--dry-run`:
- Prints:
  - project root
  - compose file used
  - resolved tags
  - selected services
  - all build/tag/login/push commands in order
- Performs **no side effects**:
  - no docker
  - no git
  - no file writes

---

## 13. Error Handling & Exit Codes

- zap continues processing services even after failures.
- Exit code:
  - `0` → all selected services succeeded
  - non-zero → any failure occurred (build, login, push, validation)

---

## 14. Implementation Guidance

### Arg Parsing
- Implement manually in Zig:
  - `std.process.argsAlloc`
  - support:
    - `--flag value`
    - `--flag=value`
    - repeatable flags
    - positional services
    - `--` terminator

### Allocation Strategy
- One `ArenaAllocator` per invocation for:
  - parsed JSON
  - derived strings
  - command argv construction

### Module Layout (Suggested)
```
src/
  main.zig
  root.zig
  cli.zig
  compose.zig
  model.zig
  git.zig
  docker_ops.zig
  registry.zig
```

---

## 15. Testing Strategy

Unit test **pure logic only** (no docker/git):

- label parsing:
  - object map vs `["k=v"]`
- registry host extraction from image strings
- buildable vs deployable selection rules
- `zap.deploy=false` opt-out behavior

---

## 16. Design Philosophy

- Minimal flags, explicit behavior
- Compose file is the source of truth
- Best-effort external interactions, strict internal validation
- Easy to change direction without rewriting core logic
