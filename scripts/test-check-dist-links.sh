#!/usr/bin/env bash
# Fixture-driven tests for scripts/check-dist-links.sh.
#
# Usage: bash scripts/test-check-dist-links.sh   (no arguments)
#
# Prints "PASS: <name>" or "FAIL: <name>: <detail>" per test, then
# "<passed>/<total> passed". Exits 0 only if every test passes.
#
# The checker is always run as "$BASH" "$CHECKER" (never via its shebang),
# so running this harness with /bin/bash 3.2 exercises the checker on 3.2.
# No test touches the network: a fake curl is placed first on PATH for
# every checker run.

set -u

echo "bash ${BASH_VERSION}"

CHECKER="$(cd "$(dirname "$0")" && pwd)/check-dist-links.sh"

TMP_BASE="${TMPDIR:-/tmp}"
WORK="$(mktemp -d "${TMP_BASE%/}/test-check-dist-links.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

CURL_LOG="$WORK/curl.log"

# --- fake curl -------------------------------------------------------------
# Logs its last argument (the URL), returns 999 if asked to follow redirects,
# emulates curl URL globbing ({} or [] in the URL without -g prints one code
# per expansion, e.g. 200200), otherwise prints a status code chosen by the URL.
mkdir -p "$WORK/bin"
{
    echo '#!/usr/bin/env bash'
    printf 'log=%q\n' "$CURL_LOG"
    cat <<'FAKE'
last=""
follow=0
globoff=0
for a in "$@"; do
    last=$a
    case $a in
        -L|--location) follow=1 ;;
        -g|--globoff) globoff=1 ;;
    esac
done
printf '%s\n' "$last" >> "$log"
if [ "$follow" -eq 1 ]; then
    printf '999'
    exit 0
fi
if [ "$globoff" -eq 0 ]; then
    case $last in
        *[{}[]*) printf '200200'; exit 0 ;;
    esac
fi
case $last in
    */releases/go/) printf '403' ;;
    */releases/redirect/) printf '301' ;;
    */releases/down/) printf '000'; exit 6 ;;
    */releases/partial/) printf '200'; exit 28 ;;
    *) printf '200' ;;
esac
exit 0
FAKE
} > "$WORK/bin/curl"
chmod +x "$WORK/bin/curl"

# --- helpers ---------------------------------------------------------------
OUT=""
RC=0
T_ERR=""
PASSED=0
TOTAL=0

# mkpage <dir> <relpath> <html-body>
mkpage() {
    mkdir -p "$(dirname "$1/$2")"
    printf '%s\n' "$3" > "$1/$2"
}

# newdir: print a fresh, empty fixture directory.
newdir() {
    mktemp -d "$WORK/fx.XXXXXX"
}

# run_checker [args...]: run the checker with the fake curl first on PATH.
run_checker() {
    : > "$CURL_LOG"
    OUT="$(PATH="$WORK/bin:$PATH" "$BASH" "$CHECKER" "$@" 2>&1)"
    RC=$?
}

fail_with() {
    if [ -z "$T_ERR" ]; then
        T_ERR="$1 -- output: $(printf '%s' "$OUT" | tr '\n' '|')"
    fi
}

assert_rc() {
    [ "$RC" = "$1" ] || fail_with "rc=$RC, expected $1"
}

assert_out_contains() {
    printf '%s\n' "$OUT" | grep -qF -- "$1" || fail_with "output lacks '$1'"
}

assert_out_not_contains() {
    if printf '%s\n' "$OUT" | grep -qF -- "$1"; then
        fail_with "output unexpectedly contains '$1'"
    fi
}

curl_calls() {
    if [ -f "$CURL_LOG" ]; then
        wc -l < "$CURL_LOG" | tr -d ' '
    else
        echo 0
    fi
}

assert_curl_calls() {
    local n
    n="$(curl_calls)"
    [ "$n" = "$1" ] || fail_with "curl called $n time(s), expected $1"
}

fail_line_count() {
    printf '%s\n' "$OUT" | grep -c '^FAIL: '
}

run_test() {
    T_ERR=""
    "$1"
    TOTAL=$((TOTAL + 1))
    if [ -z "$T_ERR" ]; then
        PASSED=$((PASSED + 1))
        echo "PASS: $1"
    else
        echo "FAIL: $1: $T_ERR"
    fi
}

MAC='https://dist.lacylights.com/releases/mac/'
RPI='https://dist.lacylights.com/releases/rpi/'

# --- offline tests ---------------------------------------------------------
t_valid_dirs_pass() {
    local d
    d="$(newdir)"
    mkpage "$d" index.html "<a href=\"$MAC\">mac</a>
<a href=\"$RPI\">rpi</a>"
    run_checker "$d"
    assert_rc 0
    assert_out_contains 'OK: 2 dist link(s) checked'
}

t_valid_file_passes() {
    local d
    d="$(newdir)"
    mkpage "$d" index.html '<a href="https://dist.lacylights.com/releases/mac/latest.json">json</a>'
    run_checker "$d"
    assert_rc 0
}

t_bare_host_fails() {
    local d
    d="$(newdir)"
    mkpage "$d" index.html '<html>
<body>
<a href="https://dist.lacylights.com">All releases</a>
</body>'
    run_checker "$d"
    assert_rc 1
    assert_out_contains 'FAIL: '
    assert_out_contains 'index.html:3: https://dist.lacylights.com (bare dist root (403))'
    assert_out_not_contains 'OK:'
}

t_bare_slash_fails() {
    local d
    d="$(newdir)"
    mkpage "$d" index.html '<a href="https://dist.lacylights.com/">x</a>'
    run_checker "$d"
    assert_rc 1
    assert_out_contains 'bare dist root (403)'
}

t_releases_root_fails() {
    local d
    d="$(newdir)"
    mkpage "$d" index.html '<a href="https://dist.lacylights.com/releases">a</a>
<a href="https://dist.lacylights.com/releases/">b</a>'
    run_checker "$d"
    assert_rc 1
    assert_out_contains 'index.html:1: https://dist.lacylights.com/releases (bare dist root (403))'
    assert_out_contains 'index.html:2: https://dist.lacylights.com/releases/ (bare dist root (403))'
}

t_no_trailing_slash_fails() {
    local d
    d="$(newdir)"
    mkpage "$d" index.html '<a href="https://dist.lacylights.com/releases/mac">mac</a>'
    run_checker "$d"
    assert_rc 1
    assert_out_contains '/releases/mac (not an allowed dist URL shape)'
}

t_http_scheme_fails() {
    local d
    d="$(newdir)"
    mkpage "$d" index.html '<a href="http://dist.lacylights.com/releases/mac/">mac</a>'
    run_checker "$d"
    assert_rc 1
}

t_uppercase_host_fails() {
    local d
    d="$(newdir)"
    mkpage "$d" index.html '<a href="https://DIST.lacylights.com/releases/mac/">mac</a>'
    run_checker "$d"
    assert_rc 1
}

t_single_quoted_fails() {
    local d
    d="$(newdir)"
    mkpage "$d" index.html "<a href='https://dist.lacylights.com'>x</a>"
    run_checker "$d"
    assert_rc 1
    assert_out_contains 'bare dist root (403)'
}

t_plain_text_url_checked() {
    local d
    d="$(newdir)"
    mkpage "$d" index.html '<p>See https://dist.lacylights.com/releases/ for builds</p>'
    run_checker "$d"
    assert_rc 1
}

t_protocol_relative_fails() {
    local d
    d="$(newdir)"
    mkpage "$d" index.html '<a href="//dist.lacylights.com/releases/mac/">mac</a>'
    run_checker "$d"
    assert_rc 1
    assert_out_contains '//dist.lacylights.com/releases/mac/ (not an allowed dist URL shape)'
}

t_query_string_fails() {
    local d
    d="$(newdir)"
    mkpage "$d" index.html '<a href="https://dist.lacylights.com/releases/mac/latest.json?x=1">j</a>'
    run_checker "$d"
    assert_rc 1
}

t_nested_html_scanned() {
    local d
    d="$(newdir)"
    mkpage "$d" index.html "<a href=\"$MAC\">mac</a>"
    mkpage "$d" docs/page.html '<a href="https://dist.lacylights.com">x</a>'
    run_checker "$d"
    assert_rc 1
    assert_out_contains 'docs/page.html:'
}

t_reports_all_failures() {
    local d n
    d="$(newdir)"
    mkpage "$d" index.html '<html>
<a href="https://dist.lacylights.com">x</a>
<p>ok</p>
<a href="https://dist.lacylights.com/releases/mac">y</a>'
    run_checker "$d"
    assert_rc 1
    assert_out_contains ':2:'
    assert_out_contains ':4:'
    n="$(fail_line_count)"
    [ "$n" = 2 ] || fail_with "expected exactly 2 FAIL lines, got $n"
}

t_non_dist_links_ignored() {
    local d
    d="$(newdir)"
    mkpage "$d" index.html '<a href="https://github.com/bbernstein/lacylights">gh</a>
<a href="https://app.lacylights.com">app</a>'
    run_checker "$d"
    assert_rc 0
    assert_out_contains 'OK: 0 dist link(s) checked'
}

t_missing_dir_errors() {
    run_checker "$WORK/nope"
    assert_rc 2
}

t_no_html_errors() {
    local d
    d="$(newdir)"
    printf 'body { color: red; }\n' > "$d/styles.css"
    run_checker "$d"
    assert_rc 2
}

t_unknown_option_errors() {
    run_checker --bogus
    assert_rc 2
}

t_offline_never_curls() {
    local d
    d="$(newdir)"
    mkpage "$d" index.html "<a href=\"$MAC\">mac</a>
<a href=\"$RPI\">rpi</a>"
    run_checker "$d"
    assert_rc 0
    assert_curl_calls 0
}

# --- online tests (fake curl) ----------------------------------------------
t_online_200_passes() {
    local d
    d="$(newdir)"
    mkpage "$d" index.html "<a href=\"$MAC\">mac</a>
<a href=\"$RPI\">rpi</a>"
    run_checker --online "$d"
    assert_rc 0
    assert_curl_calls 2
}

t_online_403_fails() {
    local d
    d="$(newdir)"
    mkpage "$d" index.html '<a href="https://dist.lacylights.com/releases/go/">go</a>'
    run_checker --online "$d"
    assert_rc 1
    assert_out_contains 'FAIL: https://dist.lacylights.com/releases/go/ (HTTP 403)'
    assert_out_not_contains 'OK:'
}

t_online_3xx_passes() {
    local d
    d="$(newdir)"
    mkpage "$d" index.html '<a href="https://dist.lacylights.com/releases/redirect/">r</a>'
    run_checker --online "$d"
    assert_rc 0
    assert_out_not_contains 'HTTP 999'
}

t_online_curl_error_fails() {
    local d
    d="$(newdir)"
    mkpage "$d" index.html "<a href=\"https://dist.lacylights.com/releases/down/\">down</a>
<a href=\"$MAC\">mac</a>"
    run_checker --online "$d"
    assert_rc 1
    assert_out_contains '(HTTP 000)'
    assert_curl_calls 2
}

# curl printed 200 but then exited non-zero (e.g. timed out): still a failure.
t_online_curl_nonzero_exit_fails() {
    local d
    d="$(newdir)"
    mkpage "$d" index.html '<a href="https://dist.lacylights.com/releases/partial/">p</a>'
    run_checker --online "$d"
    assert_rc 1
    assert_out_contains 'FAIL: https://dist.lacylights.com/releases/partial/ (HTTP 000)'
    assert_out_not_contains 'OK:'
}

t_online_dedups() {
    local d
    d="$(newdir)"
    mkpage "$d" index.html "<a href=\"$MAC\">1</a>
<a href=\"$MAC\">2</a>
<a href=\"$MAC\">3</a>"
    run_checker --online "$d"
    assert_rc 0
    assert_curl_calls 1
    assert_out_contains 'OK: 3 dist link(s) checked'
}

t_online_offline_failure_still_fails() {
    local d
    d="$(newdir)"
    mkpage "$d" index.html '<a href="https://dist.lacylights.com">x</a>'
    run_checker --online "$d"
    assert_rc 1
    assert_out_contains 'bare dist root (403)'
}

# A URL that already failed offline is not also requested online.
t_online_skips_offline_failures() {
    local d
    d="$(newdir)"
    mkpage "$d" index.html "<a href=\"https://dist.lacylights.com\">x</a>
<a href=\"$MAC\">mac</a>"
    run_checker --online "$d"
    assert_rc 1
    assert_out_contains 'bare dist root (403)'
    assert_out_not_contains '(HTTP '
    assert_curl_calls 1
    [ "$(fail_line_count)" = 1 ] || fail_with "expected 1 FAIL line, got $(fail_line_count)"
}

# A NUL byte must not make grep treat the page as binary and skip its links.
t_nul_byte_file_checked() {
    local d
    d="$(newdir)"
    printf '<p>x</p>\000\n<a href="https://dist.lacylights.com/">x</a>\n' > "$d/index.html"
    run_checker "$d"
    assert_rc 1
    assert_out_contains "FAIL: $d/index.html:2: https://dist.lacylights.com/ (bare dist root (403))"
    assert_out_not_contains 'Binary file'
}

# A symlinked page or directory is uploaded by aws s3 sync, so it is checked.
t_symlinked_page_checked() {
    local d o
    d="$(newdir)"
    o="$(newdir)"
    mkpage "$d" index.html "<a href=\"$MAC\">mac</a>"
    mkpage "$o" bad.html '<a href="https://dist.lacylights.com">x</a>'
    mkpage "$o" sub/deep.html '<a href="https://dist.lacylights.com/releases/">y</a>'
    ln -s "$o/bad.html" "$d/linked.html"
    ln -s "$o/sub" "$d/linkdir"
    run_checker "$d"
    assert_rc 1
    assert_out_contains "FAIL: $d/linked.html:1: https://dist.lacylights.com (bare dist root (403))"
    assert_out_contains "FAIL: $d/linkdir/deep.html:1: https://dist.lacylights.com/releases/ (bare dist root (403))"
}

# {} and [] in a valid file name must not be expanded by curl's URL globbing.
t_online_glob_chars_pass() {
    local d
    d="$(newdir)"
    mkpage "$d" index.html '<a href="https://dist.lacylights.com/releases/mac/latest{,}[1].json">j</a>'
    run_checker --online "$d"
    assert_rc 0
    assert_out_not_contains 'HTTP 200200'
    assert_curl_calls 1
}

# --- real site -------------------------------------------------------------
# Regression test for 2g: the shipped public/ must hold to the allowlist.
# No ROOT_DIR argument, so the checker uses its default (<repo>/public).
t_real_public_passes() {
    run_checker
    assert_rc 0
    assert_out_not_contains 'FAIL:'
    assert_out_contains 'dist link(s) checked'
}

# --- deploy gate -----------------------------------------------------------
# scripts/deploy.sh must run the offline check before any aws call. Each test
# copies deploy.sh and the checker into a temp tree (deploy.sh finds public/
# next to its own scripts/ dir) and puts a fake aws, which logs every call,
# first on PATH.
DEPLOY="$(cd "$(dirname "$0")" && pwd)/deploy.sh"
AWS_LOG="$WORK/aws.log"
mkdir -p "$WORK/awsbin"
{
    echo '#!/usr/bin/env bash'
    printf 'log=%q\n' "$AWS_LOG"
    cat <<'FAKE'
printf '%s\n' "$*" >> "$log"
exit 0
FAKE
} > "$WORK/awsbin/aws"
chmod +x "$WORK/awsbin/aws"

# run_deploy <html-body>: deploy a temp site whose public/index.html holds the body.
run_deploy() {
    local d
    d="$(newdir)"
    mkdir -p "$d/scripts"
    cp "$DEPLOY" "$CHECKER" "$d/scripts/"
    mkpage "$d/public" index.html "$1"
    : > "$AWS_LOG"
    OUT="$(PATH="$WORK/awsbin:$PATH" AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test \
        CLOUDFRONT_DISTRIBUTION_ID='' "$BASH" "$d/scripts/deploy.sh" 2>&1)"
    RC=$?
}

aws_calls() {
    grep -c "$1" "$AWS_LOG"
}

t_deploy_gate_blocks_upload() {
    run_deploy '<a href="https://dist.lacylights.com/releases/">x</a>'
    assert_rc 1
    assert_out_contains 'dist link check failed; nothing was deployed'
    [ "$(aws_calls .)" = 0 ] || fail_with "aws called $(aws_calls .) time(s), expected 0"
}

t_deploy_gate_allows_good_links() {
    run_deploy "<a href=\"$MAC\">mac</a>"
    assert_rc 0
    assert_out_contains 'OK: 1 dist link(s) checked'
    [ "$(aws_calls '^s3 sync ')" = 4 ] || fail_with "aws s3 sync called $(aws_calls '^s3 sync ') time(s), expected 4"
}

# HTML must be uploaded last, so a new page never points at a stylesheet,
# script or image that is not in the bucket yet (see CLAUDE.md, Cache Strategy).
t_deploy_uploads_html_last() {
    run_deploy "<a href=\"$MAC\">mac</a>"
    assert_rc 0
    local last
    last="$(grep '^s3 sync ' "$AWS_LOG" | tail -n 1)"
    case "$last" in
        *'--include *.html'*) ;;
        *) fail_with "last s3 sync is not the HTML one: $last" ;;
    esac
    local deletes
    deletes="$(grep -c -e '--delete' "$AWS_LOG")"
    [ "$deletes" = 1 ] || fail_with "--delete used $deletes time(s), expected 1"
    grep -e '--delete' "$AWS_LOG" | grep -q -e '--include \*\.html' \
        || fail_with "--delete is not on the HTML sync"
}

# The GitHub workflow has its own copy of the upload steps: check the same order there.
t_workflow_uploads_html_last() {
    local wf last_sync html_line
    wf="$(cd "$(dirname "$DEPLOY")/.." && pwd)/.github/workflows/deploy.yml"
    [ -f "$wf" ] || { fail_with "missing $wf"; return; }
    local deletes delete_line
    last_sync="$(grep -n 'aws s3 sync' "$wf" | tail -n 1 | cut -d: -f1)"
    [ "$(grep -c -e '--include "\*\.html"' "$wf")" = 1 ] || { fail_with "expected one HTML include in $wf"; return; }
    html_line="$(grep -n -e '--include "\*\.html"' "$wf" | cut -d: -f1)"
    [ -n "$last_sync" ] || { fail_with "no s3 sync found in $wf"; return; }
    [ "$html_line" -gt "$last_sync" ] \
        || fail_with "HTML include (line $html_line) is not in the last s3 sync (line $last_sync)"
    deletes="$(grep -c -e '--delete' "$wf")"
    [ "$deletes" = 1 ] || { fail_with "--delete used $deletes time(s) in $wf, expected 1"; return; }
    delete_line="$(grep -n -e '--delete' "$wf" | cut -d: -f1)"
    [ "$delete_line" -gt "$last_sync" ] && [ "$delete_line" -lt "$html_line" ] \
        || fail_with "--delete (line $delete_line) is not in the HTML sync (lines $last_sync-$html_line)"
}

# --- run -------------------------------------------------------------------
run_test t_valid_dirs_pass
run_test t_valid_file_passes
run_test t_bare_host_fails
run_test t_bare_slash_fails
run_test t_releases_root_fails
run_test t_no_trailing_slash_fails
run_test t_http_scheme_fails
run_test t_uppercase_host_fails
run_test t_single_quoted_fails
run_test t_plain_text_url_checked
run_test t_protocol_relative_fails
run_test t_query_string_fails
run_test t_nested_html_scanned
run_test t_reports_all_failures
run_test t_non_dist_links_ignored
run_test t_missing_dir_errors
run_test t_no_html_errors
run_test t_unknown_option_errors
run_test t_offline_never_curls
run_test t_online_200_passes
run_test t_online_403_fails
run_test t_online_3xx_passes
run_test t_online_curl_error_fails
run_test t_online_curl_nonzero_exit_fails
run_test t_online_dedups
run_test t_online_offline_failure_still_fails
run_test t_online_skips_offline_failures
run_test t_nul_byte_file_checked
run_test t_symlinked_page_checked
run_test t_online_glob_chars_pass
run_test t_real_public_passes
run_test t_deploy_gate_blocks_upload
run_test t_deploy_gate_allows_good_links
run_test t_deploy_uploads_html_last
run_test t_workflow_uploads_html_last

echo "$PASSED/$TOTAL passed"
[ "$PASSED" -eq "$TOTAL" ]
