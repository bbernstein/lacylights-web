#!/usr/bin/env bash
# Check every dist.lacylights.com link in the static site.
#
# Usage: scripts/check-dist-links.sh [--online] [ROOT_DIR]
#
#   ROOT_DIR   Directory to scan for *.html files, recursively.
#              Defaults to <repo>/public (resolved from this script's location).
#   --online   After the offline checks, also send one HEAD request per unique
#              URL (no redirects followed). 2xx and 3xx pass; anything else
#              fails. A non-zero curl exit (DNS error, timeout, ...) counts
#              as 000 even if curl already printed a status code.
#
# Every match of the case-insensitive pattern
#   (https?:)?//dist\.lacylights\.com[^"'<>[:space:]]*
# is checked, whether it is in an href, a src or plain text. Offline, a URL
# passes only if it matches one of these case-sensitive shapes:
#   DIR:  https://dist.lacylights.com/releases/<name>/   (trailing slash)
#   FILE: https://dist.lacylights.com/releases/<name>/<file>.(json|sh|tar.gz|zip|dmg|asc)
#
# The bare dist root (https://dist.lacylights.com, .../, .../releases and
# .../releases/) returns a raw S3 403. So does /releases/<name> without the
# trailing slash, which is why the DIR shape requires it.
#
# Only URLs that pass the offline shapes are requested by --online, so a bad
# link is reported once. HTML files are read as text even if they contain NUL
# bytes (grep -a). Symlinked files and directories are followed (find -L),
# as aws s3 sync follows them when it uploads. If find reports an error,
# the checker exits 2. curl runs with --globoff (-g), so {} and [] in a file
# name are requested literally.
#
# Limits: only *.html files are scanned, and only the literal
# "//dist.lacylights.com" form is matched. Links built in JavaScript, escaped
# as "\/\/dist..." in inline JSON, or placed in .js/.css files are not seen.
# Keep dist links as literal URLs in HTML.
#
# Exit codes:
#   0  all links OK (last line: "OK: <N> dist link(s) checked")
#   1  one or more bad links (each reported as a "FAIL: ..." line)
#   2  usage or setup error (unknown option, missing ROOT_DIR, no *.html files)

set -euo pipefail
export LC_ALL=C

PATTERN="(https?:)?//dist\\.lacylights\\.com[^\"'<>[:space:]]*"
DIR_RE='^https://dist\.lacylights\.com/releases/[a-z0-9-]+/$'
FILE_RE='^https://dist\.lacylights\.com/releases/[a-z0-9-]+/[^/?#]+\.(json|sh|tar\.gz|zip|dmg|asc)$'

usage() {
    echo "Usage: $0 [--online] [ROOT_DIR]"
}

online=0
root=""
while [ "$#" -gt 0 ]; do
    case $1 in
        --online)
            online=1
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        -*)
            echo "ERROR: unknown option: $1" >&2
            usage >&2
            exit 2
            ;;
        *)
            if [ -n "$root" ]; then
                echo "ERROR: more than one ROOT_DIR given" >&2
                usage >&2
                exit 2
            fi
            root=$1
            ;;
    esac
    shift
done

if [ -z "$root" ]; then
    root="$(cd "$(dirname "$0")/.." && pwd)/public"
fi

if [ ! -d "$root" ]; then
    echo "ERROR: ROOT_DIR not found: $root" >&2
    exit 2
fi

if ! files="$(find -L "$root" -type f -name '*.html' | sort)"; then
    echo "ERROR: could not list *.html files under $root" >&2
    exit 2
fi
if [ -z "$files" ]; then
    echo "ERROR: no *.html files under $root" >&2
    exit 2
fi

failed=0
count=0
urls=""

while IFS= read -r f; do
    [ -n "$f" ] || continue
    grep_rc=0
    matches="$(grep -anoiE "$PATTERN" "$f")" || grep_rc=$?
    if [ "$grep_rc" -gt 1 ]; then
        echo "ERROR: could not read $f" >&2
        exit 2
    fi
    [ -n "$matches" ] || continue

    while IFS= read -r m; do
        line=${m%%:*}
        url=${m#*:}
        count=$((count + 1))

        if [[ $url =~ $DIR_RE ]] || [[ $url =~ $FILE_RE ]]; then
            urls="${urls}${url}"$'\n'
            continue
        fi
        case $url in
            https://dist.lacylights.com | https://dist.lacylights.com/ | \
            https://dist.lacylights.com/releases | https://dist.lacylights.com/releases/)
                reason='bare dist root (403)'
                ;;
            *)
                reason='not an allowed dist URL shape'
                ;;
        esac
        echo "FAIL: $f:$line: $url ($reason)"
        failed=1
    done <<< "$matches"
done <<< "$files"

if [ "$online" -eq 1 ] && [ -n "$urls" ]; then
    unique="$(printf '%s' "$urls" | sort -u)"
    while IFS= read -r url; do
        [ -n "$url" ] || continue
        code="$(curl -sS -g -I -o /dev/null -w '%{http_code}' --max-time 20 --retry 2 "$url")" || code=000
        case $code in
            2[0-9][0-9] | 3[0-9][0-9])
                ;;
            *)
                echo "FAIL: $url (HTTP ${code:-000})"
                failed=1
                ;;
        esac
    done <<< "$unique"
fi

if [ "$failed" -ne 0 ]; then
    exit 1
fi
echo "OK: $count dist link(s) checked"
