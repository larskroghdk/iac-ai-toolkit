# Development

Use PowerShell 7.6 LTS. Install the tested development tools from an approved PowerShell Gallery source.

```powershell
Install-PSResource -Name Pester -Version 6.3.0 -Scope CurrentUser -Repository PSGallery
Install-PSResource -Name PSScriptAnalyzer -Version 1.25.0 -Scope CurrentUser -Repository PSGallery
./Validate.ps1
```

Run `./Validate.ps1 -Check Tests` or `./Validate.ps1 -Check Analysis` for focused checks. The VS Code tasks use the same commands. CI runs both checks on Windows and Linux, lints workflows with actionlint and builds the package on Windows.

Edit [engineering standards](../IacAiToolkit/standards.md), [catalogs](../IacAiToolkit/Catalog) and [schemas](../IacAiToolkit/schemas) together. Reimport the source module after code changes. Preview generated changes with `Update-IacAITooling -Path $project -WhatIf`.

Use synthetic data and disposable projects. Add a regression test for each behavior change. Keep the module source list, packaging inventory, manifest exports and command examples aligned. Format PowerShell files with the repository analyzer settings before submitting changes.
