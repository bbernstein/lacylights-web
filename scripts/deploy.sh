#!/bin/bash
# deploy.sh - Deploy www.lacylights.com to S3 and invalidate CloudFront cache
#
# Usage: ./scripts/deploy.sh [--no-invalidate]
#
# Environment variables:
#   AWS_ACCESS_KEY_ID       - AWS access key (required)
#   AWS_SECRET_ACCESS_KEY   - AWS secret key (required)
#   AWS_REGION              - AWS region (default: us-east-1)
#   S3_BUCKET               - S3 bucket name (default: lacylights-www)
#   CLOUDFRONT_DISTRIBUTION_ID - CloudFront distribution ID (optional)

set -e

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
PUBLIC_DIR="$PROJECT_DIR/public"
S3_BUCKET="${S3_BUCKET:-lacylights-www}"
AWS_REGION="${AWS_REGION:-us-east-1}"
INVALIDATE=true

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Parse arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        --no-invalidate)
            INVALIDATE=false
            shift
            ;;
        *)
            echo -e "${RED}Unknown option: $1${NC}"
            echo "Usage: $0 [--no-invalidate]"
            exit 1
            ;;
    esac
done

echo -e "${GREEN}=== LacyLights WWW Deployment ===${NC}"
echo -e "${YELLOW}Bucket: s3://$S3_BUCKET${NC}"
echo -e "${YELLOW}Source: $PUBLIC_DIR${NC}"

# Check if AWS CLI is installed
if ! command -v aws &> /dev/null; then
    echo -e "${RED}Error: AWS CLI is not installed${NC}"
    exit 1
fi

# Check if public directory exists
if [ ! -d "$PUBLIC_DIR" ]; then
    echo -e "${RED}Error: Public directory not found: $PUBLIC_DIR${NC}"
    exit 1
fi

# Check dist.lacylights.com links before anything is uploaded
echo -e "${GREEN}Checking dist links...${NC}"
if ! bash "$SCRIPT_DIR/check-dist-links.sh" "$PUBLIC_DIR"; then
    echo -e "${RED}Error: dist link check failed; nothing was deployed${NC}"
    exit 1
fi

# Check AWS credentials
if [ -z "$AWS_ACCESS_KEY_ID" ] || [ -z "$AWS_SECRET_ACCESS_KEY" ]; then
    echo -e "${YELLOW}Warning: AWS credentials not set in environment${NC}"
    echo "Using default AWS CLI configuration..."
fi

# Check if bucket exists
if ! aws s3 ls "s3://$S3_BUCKET" --region "$AWS_REGION" &> /dev/null; then
    echo -e "${RED}Error: Bucket does not exist or is not accessible: $S3_BUCKET${NC}"
    exit 1
fi

# Sync CSS files with long cache
echo -e "\n${GREEN}Uploading CSS files...${NC}"
aws s3 sync "$PUBLIC_DIR" "s3://$S3_BUCKET" \
    --region "$AWS_REGION" \
    --exclude "*" \
    --include "*.css" \
    --cache-control "max-age=31536000, immutable" \
    --content-type "text/css"

# Sync JS files with long cache
echo -e "${GREEN}Uploading JS files...${NC}"
aws s3 sync "$PUBLIC_DIR" "s3://$S3_BUCKET" \
    --region "$AWS_REGION" \
    --exclude "*" \
    --include "*.js" \
    --cache-control "max-age=31536000, immutable" \
    --content-type "application/javascript"

# Sync images with long cache
echo -e "${GREEN}Uploading images...${NC}"
aws s3 sync "$PUBLIC_DIR" "s3://$S3_BUCKET" \
    --region "$AWS_REGION" \
    --exclude "*" \
    --include "*.svg" \
    --include "*.png" \
    --include "*.jpg" \
    --include "*.jpeg" \
    --include "*.gif" \
    --include "*.ico" \
    --include "*.webp" \
    --cache-control "max-age=31536000, immutable"

# Sync HTML last, with short cache, so a new page never points at a
# CSS/JS/image file that is not uploaded yet
echo -e "${GREEN}Uploading HTML files...${NC}"
aws s3 sync "$PUBLIC_DIR" "s3://$S3_BUCKET" \
    --region "$AWS_REGION" \
    --delete \
    --exclude "*" \
    --include "*.html" \
    --cache-control "max-age=300" \
    --content-type "text/html"

echo -e "${GREEN}Upload complete!${NC}"

# CloudFront invalidation
if [ "$INVALIDATE" = true ] && [ -n "$CLOUDFRONT_DISTRIBUTION_ID" ]; then
    echo -e "\n${GREEN}Creating CloudFront invalidation...${NC}"
    INVALIDATION_ID=$(aws cloudfront create-invalidation \
        --distribution-id "$CLOUDFRONT_DISTRIBUTION_ID" \
        --paths "/*" \
        --query 'Invalidation.Id' \
        --output text)
    echo -e "${GREEN}Invalidation created: $INVALIDATION_ID${NC}"
elif [ "$INVALIDATE" = true ]; then
    echo -e "\n${YELLOW}Skipping CloudFront invalidation (CLOUDFRONT_DISTRIBUTION_ID not set)${NC}"
fi

echo -e "\n${GREEN}=== Deployment Complete ===${NC}"
echo "Site: https://www.lacylights.com"
