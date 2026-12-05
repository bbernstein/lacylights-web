# CLAUDE.md

This file provides guidance to Claude Code when working with the LacyLights website repository.

## Project Overview

LacyLights Web is the **marketing website** for LacyLights, hosted at [www.lacylights.com](https://www.lacylights.com). It's a static site served via S3 + CloudFront.

**Role in LacyLights Ecosystem:**
- Marketing landing page for the project
- Links to demo app, downloads, and documentation
- First impression for potential users

## Development Commands

### Local Development
```bash
# Start local server (Python)
cd public && python -m http.server 8000

# Start local server (Node)
npx http-server public -p 8000
```

### Deployment
```bash
# Manual deploy (requires AWS credentials)
./scripts/deploy.sh

# Deploy without CloudFront invalidation
./scripts/deploy.sh --no-invalidate
```

### Checks
```bash
# Tests for the link checker (offline, uses a fake curl)
bash scripts/test-check-dist-links.sh

# Check dist.lacylights.com links in public/ (add --online to also request each URL)
bash scripts/check-dist-links.sh [--online]

# Lint the link-check and deploy scripts
shellcheck scripts/check-dist-links.sh scripts/test-check-dist-links.sh scripts/deploy.sh
```

`ci.yml` runs these on every PR. `deploy.yml` and `scripts/deploy.sh` both run the offline link check before syncing to S3.

**Dist link rule:** links to dist.lacylights.com must be `https://dist.lacylights.com/releases/<name>/` (with the trailing slash) or a release file directly in that folder, `https://dist.lacylights.com/releases/<name>/<file>` ending in `.json`, `.sh`, `.tar.gz`, `.zip`, `.dmg` or `.asc`. The bare root returns 403. Anything else, including versioned subfolders such as `/releases/go/v0.5.0/...` and other extensions such as `checksums.txt`, fails the check by design (the allowlist fails closed). To link one, widen `FILE_RE` in `scripts/check-dist-links.sh` and add a test for the new shape in the same PR.

## PR Review

PRs get two automated Claude reviews from GitHub Actions. The inline review skips draft PRs (it runs once the PR is marked ready for review) and PRs pushed by bots other than Dependabot and `claude[bot]`.

| Workflow | What it posts |
|----------|---------------|
| `.github/workflows/claude-code-review.yml` | One overview comment on the PR |
| `.github/workflows/claude-inline-review.yml` | Inline comments on changed lines, tagged `[blocking]` or `[suggestion]` |

A third workflow, `.github/workflows/claude.yml`, runs Claude when someone writes `@claude` in a PR or issue.

Rules for editing these files:

- `claude-inline-review.yml` must stay byte-identical to the copy in the other LacyLights code repos (go, fe, mcp, test, rpi, terraform, mac). Never edit it here alone: change it in every repo at once. `make check-workflow-drift` in lacylights-test compares the copies.
- `claude-code-review.yml` and `claude.yml` are the same files that go, fe and mcp use. Keep them that way; do not make a web-only version.
- A PR that edits one of these workflow files is not reviewed by the edited workflow, because claude-code-action only runs a workflow that matches the copy on the default branch. Review such a PR locally instead.
- All three need the `CLAUDE_CODE_OAUTH_TOKEN` repository secret. PRs from forks get no secrets, so on a fork PR the inline review skips itself and passes, and the overview review is expected to fail. Neither is a required check, so this does not block a merge. Do not change the shared files to "fix" it.

## Architecture

### Directory Structure
```
lacylights-web/
├── public/              # All static content goes here
│   ├── index.html       # Landing page
│   ├── styles.<date>.css  # Global styles (rename on every change)
│   └── images/          # Images, icons, logos
├── scripts/
│   ├── deploy.sh                # Deployment script
│   ├── check-dist-links.sh      # Validates dist.lacylights.com links
│   └── test-check-dist-links.sh # Tests for the checker
└── .github/workflows/
    ├── deploy.yml                # CI/CD pipeline
    ├── ci.yml                    # PR checks
    ├── claude-inline-review.yml  # Claude line-level PR review (shared, keep identical)
    ├── claude-code-review.yml    # Claude overview PR review comment
    └── claude.yml                # Runs Claude when someone writes @claude
```

### Hosting Stack
| Component | Service |
|-----------|---------|
| Storage | S3 bucket `lacylights-www` |
| CDN | CloudFront |
| DNS | Route 53 |
| SSL | ACM Certificate |

Infrastructure is managed in `lacylights-terraform`.

## Content Guidelines

### File Organization
- All public content goes in `public/`
- Images go in `public/images/`
- Keep the site lightweight and fast-loading

### Cache Strategy
| File Type | Cache Duration | Reason |
|-----------|---------------|--------|
| HTML | 5 minutes | Content updates frequently |
| CSS/JS | 1 year (immutable) | Versioned assets |
| Images | 1 year (immutable) | Rarely change |

CSS is cached for a year and CloudFront leaves query strings out of its cache key, so `?v=` does not help. **Every change to the stylesheet must rename it** (`public/styles.<YYYYMMDD>.css`; if that name was already used, add `-2`, `-3`, ...) and update the `<link>` in `index.html` in the same PR. Do the same for any JS or image file you change. Both deploy paths in this repo (`deploy.yml` and `scripts/deploy.sh`) upload HTML last, so a new page never points at a file that is not uploaded yet. **Do not run `lacylights-terraform/scripts/deploy-www.sh`:** it syncs an old copy of the site to the same bucket with `--delete`, which would remove the current page and stylesheet. Removing that copy is planned.

### Design Principles
- Dark theme matching the app
- Mobile-responsive
- Minimal JavaScript (static site)
- Fast load times

## Deployment

### CI/CD Flow
1. Merge a pull request into `main`. CI runs the link checks on the PR, but "Dist link check" is not a required status check, so a red run can still be merged. Do not merge one: the deploy gate below would then stop every deploy of `main` until the link is fixed.
2. GitHub Actions triggers
3. The offline dist link check runs; a failure stops the deploy
4. Files sync to S3 with appropriate cache headers
5. CloudFront cache invalidated (if configured)

### GitHub Secrets Required
- `AWS_ACCESS_KEY_ID`
- `AWS_SECRET_ACCESS_KEY`
- `CLAUDE_CODE_OAUTH_TOKEN` - used by all three Claude workflows: the two PR reviews and the @claude responder (not by the deploy)

### GitHub Variables (Optional)
- `CLOUDFRONT_DISTRIBUTION_ID` - For cache invalidation

## Related Repositories

| Repository | Relationship |
|------------|--------------|
| [lacylights-terraform](https://github.com/bbernstein/lacylights-terraform) | Manages hosting infrastructure |
| [lacylights-fe](https://github.com/bbernstein/lacylights-fe) | App frontend (different from this marketing site) |
| [lacylights](https://github.com/bbernstein/lacylights) | Main documentation |

## Important Notes

- This is a **static site** - no server-side code
- Changes to `main` auto-deploy within minutes
- CloudFront may cache for up to 5 minutes even after invalidation
- Test locally and run the checks before opening a pull request
