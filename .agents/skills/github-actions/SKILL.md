---
name: github-actions
description: 'Develop secure GitHub Actions workflows'
---

# github-actions

Use for CI/CD workflow changes.

## Prerequisites

- Runner, permissions, environments, and secrets are known.

## Rules

- Pin actions to immutable revisions.
- Use least-privilege GITHUB_TOKEN permissions.
- Keep secrets out of logs and outputs.

## Validation

- Run actionlint or equivalent and isolated workflow tests.
