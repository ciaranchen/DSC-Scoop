# AGENTS.md

## Domain facts

- DSC v3 command-based resources receive JSON on stdin, emit JSON on stdout. Nothing else may go to stdout — write diagnostics to stderr.
- Exit code 0 = success (for `set` and `test`) or resource-found (for `get`). Non-zero = failure.
- `scoop export` outputs `{buckets: [...], apps: [...]}`. App items: `Name`, `Version`, `Source`, `Updated`, `Info`.
  - `Info` is a comma-separated string. "Global install" means global scope; "Held package" means hold.
  - No `global` boolean field exists on export items — derive scope from Info.
- DSC does NOT expand `${PATH}` in `args` — only in `executable`. Use absolute paths in manifests.

## Manifest generation

- Templates live in `manifests/*.dsc.resource.json.template` with `__INSTALL_PATH__` placeholder.
- `scripts/install.ps1` replaces the placeholder with `(Resolve-Path .)` output and writes manifests to project root.
- Generated root manifests are in `.gitignore`. Always run `install.ps1` after clone before testing.

## Testing

```powershell
# Single resource (no DSC config needed):
'{"name":"git"}' | pwsh -NoProfile -File src/ScoopPackage.ps1 get
'{"name":"main"}' | pwsh -NoProfile -File src/ScoopBucket.ps1 get
'{"name":"aria2-enabled"}' | pwsh -NoProfile -File src/ScoopConfig.ps1 get

# With DSC (after install.ps1 + DSC_RESOURCE_PATH set):
dsc resource get --resource Scoop/Package --input '{"name":"git"}'
dsc resource test --resource Scoop/Package --input '{"name":"git","ensure":"present"}'
dsc config test --file test/dsc-test.yaml
```

- `dsc config set` performs real Scoop installs/uninstalls. Test it only against disposable packages.
- Each resource call launches separate pwsh+scoop processes — tests take ~5s per resource.

## Code conventions

- `Write-JsonOutput` is the only stdout path. Never use `Write-Host` or `Write-Output` in resource scripts.
- `Invoke-Scoop` captures Scoop output streams so DSC never sees Scoop's progress text on stdout.
- `Get-PackageState` for absent packages returns only `{name, ensure}` — no null fields; DSC schema validation rejects `null` for `"type": "string"` properties.
- Error messages go through `throw` (caught by the outer `try/catch` which writes a JSON error to stdout).