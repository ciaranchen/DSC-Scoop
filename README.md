# DSC-Scoop

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![DSC v3](https://img.shields.io/badge/DSC-v3.3%2B-purple)](https://github.com/PowerShell/DSC)
[![CI](https://github.com/ciaranchen/DSC-Scoop/actions/workflows/ci.yml/badge.svg)](https://github.com/ciaranchen/DSC-Scoop/actions/workflows/ci.yml)

[中文](README.zh-CN.md)

DSC-Scoop provides command-based [DSC v3](https://github.com/PowerShell/DSC) resources for declaratively managing [Scoop](https://scoop.sh/) packages and buckets on Windows.

With DSC-Scoop you can describe the Scoop state you want in a YAML configuration file, and let DSC converge your system to that state — similar to how NixOS `configuration.nix` or Ansible playbooks work.

## Features

| Resource | Capabilities |
| --- | --- |
| `Scoop/Package` | Inspect, install, uninstall, and version-switch Scoop packages. Track active version, user/global scope, source bucket, and hold state. |
| `Scoop/Bucket` | Inspect, add, and remove Scoop buckets. Configure custom source URLs. |
| `Scoop/Config` | Inspect, set, and remove custom Scoop configuration keys. |

- Zero external dependencies beyond Scoop itself.
- DSC-native: works with any DSC v3 tooling.
- Schema-validated: DSC checks every property before it reaches Scoop.

## Requirements

- Windows with [Scoop](https://scoop.sh/) installed for the account that runs DSC.
- PowerShell 7+ (`pwsh`) on `PATH`.
- [DSC v3](https://github.com/PowerShell/DSC) (`dsc`) on `PATH`.

> **Note:** Global package management (`scope: global`) requires a Scoop global installation and may need an elevated session. The resources run with the current user's permissions and do not elevate themselves.

## Quick Start

### 1. Clone and install

```powershell
git clone https://github.com/ciaranchen/DSC-Scoop.git
cd DSC-Scoop
.\scripts\install.ps1
```

The install script generates resource manifests with the correct paths for your machine.

### 2. Configure DSC discovery

Add the project root to `DSC_RESOURCE_PATH`:

```powershell
# Current session only:
$env:DSC_RESOURCE_PATH = "$PWD;$env:DSC_RESOURCE_PATH"

# Persistent (recommended):
[Environment]::SetEnvironmentVariable('DSC_RESOURCE_PATH', $PWD, 'User')
```

> Restart your terminal after setting the persistent variable.

### 3. Verify

```powershell
dsc resource list 'Scoop/*'
```

Expected output:
```
Scoop/Bucket
Scoop/Package
```

### 4. Try it

```powershell
# Query what Scoop knows about Git
dsc resource get --resource Scoop/Package --input '{"name":"git"}'

# Check if Git is installed
dsc resource test --resource Scoop/Package --input '{"name":"git","ensure":"present"}'

# Preview a full configuration
dsc config test --file .\examples\scoop.yaml
```

## Configuration Example

Create `scoop.yaml`:

```yaml
$schema: https://raw.githubusercontent.com/PowerShell/DSC/main/schemas/v3/config/document.yaml
resources:
  - name: Git
    type: Scoop/Package
    properties:
      name: git
      ensure: present

  - name: Neovim
    type: Scoop/Package
    properties:
      name: neovim
      ensure: present

  - name: Main bucket
    type: Scoop/Bucket
    properties:
      name: main
      ensure: present

  - name: Extras bucket
    type: Scoop/Bucket
    properties:
      name: extras
      ensure: present

  - name: Aria2 integration
    type: Scoop/Config
    properties:
      name: aria2-enabled
      ensure: present
      value: "True"
```

Then:

```powershell
# See what would change
dsc config test --file .\scoop.yaml

# Apply the configuration
dsc config set --file .\scoop.yaml
```

More examples are in the [`examples/`](examples/) directory.

## Resource Reference

### `Scoop/Package`

| Property  | Type                  | Default   | Description |
| --------- | --------------------- | --------- | ----------- |
| `name`    | string                | required  | Scoop package name. |
| `ensure`  | `present` \| `absent` | `present` | Whether the package should be installed. `absent` removes **all** installed versions (purge). |
| `version` | string                | —         | Desired active version. Installs or switches to it. |
| `scope`   | `user` \| `global`    | `user`    | Installation scope. |
| `bucket`  | string                | —         | Expected source bucket (checked, not enforced during install). |
| `hold`    | boolean               | `false`   | Whether Scoop should hold the package (prevent updates). |

### `Scoop/Bucket`

| Property   | Type                  | Default   | Description |
| ---------- | --------------------- | --------- | ----------- |
| `name`     | string                | required  | Bucket name. |
| `ensure`   | `present` \| `absent` | `present` | Whether the bucket should be present. |
| `source`   | string (uri)          | —         | Git URL used when adding the bucket. |
| `branch`   | string                | —         | Git branch; requires `source`. |
| `revision` | string                | —         | Reserved for future commit pinning. |

### `Scoop/Config`

| Property | Type                  | Default   | Description |
| -------- | --------------------- | --------- | ----------- |
| `name`   | string                | required  | Scoop configuration key. |
| `ensure` | `present` \| `absent` | `present` | `present` sets or checks a value; `absent` removes the custom value and restores Scoop's default behavior. |
| `value`  | string                | —         | Required when `ensure: present`; interpreted as a string. |

## How It Works

DSC-Scoop resources are **command-based DSC v3 resources** — plain PowerShell scripts invoked by DSC over stdio JSON protocol:

1. DSC reads the resource manifest (`.dsc.resource.json`) to find the PowerShell scripts.
2. DSC sends resource properties as JSON on stdin.
3. The script queries or modifies Scoop state, then writes JSON back to stdout.
4. DSC validates the output against the embedded JSON Schema.

No DSC modules, no third-party dependencies — just PowerShell and Scoop.

## Current Limitations

- **Scoop CLI dependency:** State inspection uses `scoop export` JSON output. Behavior is tested against current Scoop CLI and may need adjustment for older versions.
- **No bucket auto-add:** Package `bucket` is a state assertion only. Declare bucket resources separately.
- **No revision pinning:** Bucket revision locking is reserved for a future release.
- **No alias/cache resources:** These are planned for a later phase.
- **Execution time:** Each resource call launches `pwsh` and `scoop` separately, so config tests take ~5 seconds per resource. Group related resources to minimize overhead.
- **Ordering:** DSC does not guarantee execution order. If a package requires a bucket, add the bucket first or run `dsc config set` multiple times.

## Development

### Project Structure

```
DSC-Scoop/
├── manifests/               # Manifest templates (with __INSTALL_PATH__)
├── src/                     # PowerShell resource implementations
│   ├── ScoopPackage.ps1
│   ├── ScoopBucket.ps1
│   └── ScoopConfig.ps1
├── scripts/
│   └── install.ps1          # Install / path setup
├── examples/
│   └── scoop.yaml
└── test/
    └── dsc-test.yaml
```

### Debugging

Run a resource script directly with JSON on stdin:

```powershell
'{"name":"git"}' | pwsh -NoProfile -File .\src\ScoopPackage.ps1 get
'{"name":"extras"}' | pwsh -NoProfile -File .\src\ScoopBucket.ps1 get
'{"name":"aria2-enabled"}' | pwsh -NoProfile -File .\src\ScoopConfig.ps1 get
```

The three operations are `get`, `test`, and `set`. Each expects resource properties on stdin and writes JSON to stdout.

### Regenerating manifests

After cloning or moving the project:

```powershell
.\scripts\install.ps1
```

This replaces `__INSTALL_PATH__` in the templates with the absolute project path.

## License

MIT. See [`LICENSE`](LICENSE).
