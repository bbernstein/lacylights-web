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

## Architecture

### Directory Structure
```
lacylights-web/
├── public/              # All static content goes here
│   ├── index.html       # Landing page
│   ├── styles.css       # Global styles
│   └── images/          # Images, icons, logos
├── scripts/
│   └── deploy.sh        # Deployment script
└── .github/workflows/
    └── deploy.yml       # CI/CD pipeline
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

### Design Principles
- Dark theme matching the app
- Mobile-responsive
- Minimal JavaScript (static site)
- Fast load times

## Deployment

### CI/CD Flow
1. Push to `main` branch
2. GitHub Actions triggers
3. Files sync to S3 with appropriate cache headers
4. CloudFront cache invalidated (if configured)

### GitHub Secrets Required
- `AWS_ACCESS_KEY_ID`
- `AWS_SECRET_ACCESS_KEY`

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
- Test locally before pushing to main
