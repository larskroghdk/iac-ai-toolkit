---
name: powershell-development
description: 'Develop and test maintainable PowerShell automation'
---

# powershell-development

Use for PowerShell scripts, modules, DSC, or Windows automation.

## Prerequisites

- PowerShell 7.6 LTS or a documented compatible minimum version is available.

## Rules

- Use approved verbs, advanced functions, parameter validation, and explicit terminating errors.
- Use try/finally for cleanup and SupportsShouldProcess for changes.
- Use Pester and PSScriptAnalyzer and test supported PowerShell versions.

## Validation

- Run Pester and PSScriptAnalyzer.
- Test WhatIf, Confirm, failure, and cleanup behavior.
