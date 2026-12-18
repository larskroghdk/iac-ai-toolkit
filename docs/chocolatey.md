# Chocolatey package

Build on Windows with PowerShell 7.6 LTS and Chocolatey CLI 2.x. CI uses Chocolatey 2.8.0. The module and nuspec versions must agree.

```powershell
./packaging/chocolatey/build-chocolatey.ps1 -SkipPack
$build = ./packaging/chocolatey/build-chocolatey.ps1
$build.Package
```

The first command validates a staged module and cleans it up. The second also packs and checks the archive under `artifacts/chocolatey/`.

## Install and remove

Use an elevated shell on a disposable Windows machine with PowerShell 7.6 and Chocolatey already installed. Review the package before installing.

```powershell
choco install iac-ai-toolkit --source $build.OutputDirectory --version $build.Version
Import-Module IacAiToolkit
Get-Command -Module IacAiToolkit
choco uninstall iac-ai-toolkit
```

The package installs under `%ProgramFiles%\PowerShell\Modules\IacAiToolkit\<version>`. The wrapper remains inside the package tools directory. Other module versions and foreign files are preserved. Installation rejects a conflicting destination. Uninstall preserves modified files, which may need manual review before reinstallation.

## Release

Run the publishing workflow with the committed version and publication disabled to exercise validation and packing. For actual publication, configure a protected `v<version>` tag and a `chocolatey` environment requiring review. Store `CHOCOLATEY_API_KEY` as an environment secret. Only enable publication for a reviewed release on an isolated runner. The CLI receives the key as a process argument. Never enable shell or process tracing for this step.
