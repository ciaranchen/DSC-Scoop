# Contributing

Thanks for helping improve DSC-Scoop.

## Before opening an issue

Include:

- Windows version and whether the session is elevated.
- Output of `dsc --version`, `$PSVersionTable.PSVersion`, and `scoop --version`.
- The resource operation and a sanitized input document.
- Relevant error output, with tokens, private paths, and other sensitive data removed.

## Changes

Keep resource behavior declarative and idempotent. Do not print status or diagnostic text to standard output: DSC expects JSON there. Write diagnostics to standard error and return a nonzero exit code when an operation fails. Avoid silently changing an existing bucket source or elevating privileges.

Before submitting a resource change, validate the manifest with DSC, check both `get` and `test` for representative inputs, and document any unsupported behavior. Tests that invoke `set` should use an isolated Scoop installation or a disposable Windows environment.

## Pull requests

Describe the behavior changed, the DSC and Scoop versions used, and how you verified it. Keep pull requests focused and update the README when a user-visible property or limitation changes.
