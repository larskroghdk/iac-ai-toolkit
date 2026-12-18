# IaC AI Toolkit

Use PowerShell 7.6 LTS. See [development setup](.github/CONTRIBUTING.md) and [engineering standards](IacAiToolkit/standards.md).

## Code

- Keep exported commands in `IacAiToolkit/Public` and helpers in `IacAiToolkit/Private`. Update the manifest, module loader and packaging inventory together.
- Use descriptive names. Write one parameter or hashtable entry per line. Avoid comments, semicolons and unnecessary blank lines.
- Format with `PSScriptAnalyzerSettings.psd1`. Wrap lines at 120 characters. Maintain [external command help](IacAiToolkit/en-US/IacAiToolkit-help.xml).
- Use transactions for project changes. Preserve user edits, respect `-WhatIf` and test rollback in disposable projects.

## Skills

Copilot, Codex and Antigravity share [workspace skills](.agents/skills). Claude Code uses [Claude skills](.claude/skills). Maintain both from [the catalog](IacAiToolkit/Catalog/skills.json). Update schemas when the format changes.

## Checks

Add regression tests for behavior changes and run `./Validate.ps1`. For packaging changes, also run `./packaging/chocolatey/build-chocolatey.ps1 -SkipPack` on Windows. Report skipped checks. Do not publish, start MCP servers or access infrastructure during validation.
