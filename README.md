# LacyLights Website

Marketing website for LacyLights at [www.lacylights.com](https://www.lacylights.com).

## Overview

This repository contains the static website content for the LacyLights marketing site. The site is hosted on AWS S3 and served via CloudFront CDN.

## Structure

```
lacylights-web/
├── public/              # Static website content
│   ├── index.html       # Landing page
│   ├── styles.<date>.css  # Styles (date in the name, see CLAUDE.md)
│   └── images/          # Images and icons
├── scripts/
│   ├── deploy.sh                # Manual deployment script
│   ├── check-dist-links.sh      # Validates dist.lacylights.com links
│   └── test-check-dist-links.sh # Tests for the checker
├── .github/workflows/
│   ├── deploy.yml                # Auto-deploy on push to main
│   ├── ci.yml                    # PR checks
│   ├── claude-inline-review.yml  # Claude line-level PR review (shared, keep identical)
│   ├── claude-code-review.yml    # Claude overview PR review comment
│   └── claude.yml                # Runs Claude when someone writes @claude
├── README.md
└── CLAUDE.md
```

## Development

### Local Preview

Open `public/index.html` in your browser, or use a local server:

```bash
# Python 3
cd public && python -m http.server 8000

# Node.js (if http-server is installed)
npx http-server public -p 8000
```

Then visit http://localhost:8000

### Making Changes

1. Edit files in `public/`
2. Preview locally
3. Run the checks:
   ```bash
   bash scripts/test-check-dist-links.sh
   bash scripts/check-dist-links.sh
   shellcheck scripts/check-dist-links.sh scripts/test-check-dist-links.sh scripts/deploy.sh
   ```
4. Commit on a branch and open a pull request. `main` only accepts changes
   through a pull request, and CI runs the checks above on every PR. The CI
   check is not a required status check, so make sure it is green before you
   merge. A bad link merged into `main` stops every later deploy at the
   link-check gate until it is fixed.
5. When the PR is merged, GitHub Actions deploys `main` to S3

## Deployment

### Automatic (CI/CD)

Merging a pull request into `main` triggers automatic deployment via GitHub Actions.

**Required GitHub Secrets:**
- `AWS_ACCESS_KEY_ID` - AWS access key with S3 write permissions
- `AWS_SECRET_ACCESS_KEY` - AWS secret key
- `CLAUDE_CODE_OAUTH_TOKEN` - used by all three Claude workflows: the two PR reviews and the @claude responder (not by the deploy)

**Optional GitHub Variables:**
- `CLOUDFRONT_DISTRIBUTION_ID` - For cache invalidation

### Manual

```bash
# Set AWS credentials
export AWS_ACCESS_KEY_ID="..."
export AWS_SECRET_ACCESS_KEY="..."

# Deploy
./scripts/deploy.sh

# Deploy without CloudFront invalidation
./scripts/deploy.sh --no-invalidate
```

## URLs

| URL | Purpose |
|-----|---------|
| https://www.lacylights.com | Marketing site (this repo) |
| https://lacylights.com | Redirects to www |
| https://app.lacylights.com | Live demo |
| https://dist.lacylights.com/releases/mac/ | macOS release downloads |
| https://dist.lacylights.com/releases/rpi/ | Raspberry Pi release downloads |

## Infrastructure

The hosting infrastructure is managed in [lacylights-terraform](https://github.com/bbernstein/lacylights-terraform):
- S3 bucket: `lacylights-www`
- CloudFront distribution for HTTPS and caching
- Route 53 DNS records

## License

MIT License - See LICENSE file
