#!/usr/bin/env bash
# Local test of portfolio-ab.conf: runs nginx on :8080 against two fake builds and checks every rule.
# Usage: bash ab-nginx/test-config.sh   (needs nginx and curl; touches nothing outside a temp folder)
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
T="$(mktemp -d)"; chmod 755 "$T"
trap 'nginx -c "$T/nginx.conf" -p "$T" -s stop 2>/dev/null || true; rm -rf "$T"' EXIT
mkdir -p "$T/logs"
for v in a b; do
  R="$T/www/$v/releases/1"
  mkdir -p "$R/de" "$R/projects" "$R/assets"
  echo "$v-home" > "$R/index.html"; echo "$v-404" > "$R/404.html"; echo "$v-de404" > "$R/de/404.html"
  echo "$v-robots" > "$R/robots.txt"; echo "$v-llms" > "$R/de/llms.txt"; echo "$v-js" > "$R/assets/x.js"
  echo "$v-navig" > "$R/projects/navig.html"
  ln -s releases/1 "$T/www/$v/current"
done
echo "a-interview" > "$T/www/a/releases/1/interview-framework.html"

write_conf() { # $1 = split on (0/1), $2 = force ("" / a / b)
  sed -e "s#/var/www/portfolio#$T/www#" -e 's/listen 80;/listen 8080;/' -e '/listen \[::\]:80;/d' \
      -e "/map \$host \$ab_split_on {/,/}/s/default [01];/default $1;/" \
      -e "/map \$host \$ab_force {/,/}/s/default \"[ab]*\";/default \"$2\";/" \
      "$HERE/portfolio-ab.conf" > "$T/ab.conf"
  cat > "$T/nginx.conf" <<CONF
pid $T/nginx.pid; error_log $T/logs/error.log; events {}
http { include /etc/nginx/mime.types; access_log off; client_body_temp_path $T/cb; proxy_temp_path $T/p;
  fastcgi_temp_path $T/f; uwsgi_temp_path $T/u; scgi_temp_path $T/s; include $T/ab.conf; }
CONF
  if [ -f "$T/nginx.pid" ]; then nginx -c "$T/nginx.conf" -p "$T" -s reload; sleep 0.3; else nginx -c "$T/nginx.conf" -p "$T"; fi
}

fail=0
get() { curl -s -o "$T/body" -D "$T/head" -H 'Host: erhamza.tech' "$@"; }
check() { # name, expected body, expect cookie (yes/no)
  local body; body="$(cat "$T/body")"
  local ck=no; grep -qi '^set-cookie: ab_variant=' "$T/head" && ck=yes
  if [ "$body" = "$2" ] && [ "$ck" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: body=$body cookie=$ck"; fail=1; fi
}
UA='Mozilla/5.0 (Windows NT 10.0) Chrome/131'

write_conf 0 ""
get -A "$UA" http://127.0.0.1:8080/;                                  check "test off: A, no cookie" a-home no
get -A "$UA" "http://127.0.0.1:8080/?variant=b";                      check "?variant=b: B, cookie" b-home yes
get -A "$UA" -b ab_variant=b http://127.0.0.1:8080/projects/navig;    check "cookie b sticks, clean URL" b-navig no
get -A "$UA" -b ab_variant=b http://127.0.0.1:8080/robots.txt;        check "SEO file from A even with cookie b" a-robots no
get -A "$UA" -b ab_variant=b http://127.0.0.1:8080/de/llms.txt;       check "localized llms from A" a-llms no
get -A "$UA" -b ab_variant=x http://127.0.0.1:8080/;                  check "invalid cookie ignored" a-home no
get -A "Googlebot/2.1" "http://127.0.0.1:8080/";                     check "bot: A, no cookie" a-home no
get -A "$UA" -b ab_variant=b http://127.0.0.1:8080/de/nope;           check "localized 404 from B" b-de404 no
get -A "$UA" -b ab_variant=b http://127.0.0.1:8080/interview-framework; grep -q '^HTTP/1.1 301' "$T/head" && echo "ok   B redirects /interview-framework" || { echo "FAIL interview redirect"; fail=1; }
get -A "$UA" http://127.0.0.1:8080/interview-framework;                check "A keeps /interview-framework" a-interview no
get -A "$UA" http://127.0.0.1:8080/assets/x.js; grep -qi 'cache-control: public, max-age=31536000, immutable' "$T/head" && echo "ok   hashed assets immutable" || { echo "FAIL assets cache"; fail=1; }
get -A "$UA" http://127.0.0.1:8080/; grep -qi 'cache-control: no-cache' "$T/head" && echo "ok   HTML no-cache" || { echo "FAIL html cache"; fail=1; }

write_conf 1 ""
a=0; b=0; cookies=0
for i in $(seq 1 200); do
  get -A "$UA" http://127.0.0.1:8080/
  case "$(cat "$T/body")" in a-home) a=$((a+1));; b-home) b=$((b+1));; esac
  grep -qi '^set-cookie: ab_variant=' "$T/head" && cookies=$((cookies+1))
done
if [ "$cookies" -eq 200 ] && [ "$a" -gt 60 ] && [ "$b" -gt 60 ]; then echo "ok   test on: 200 new visitors split $a A / $b B, all got a cookie"; else echo "FAIL split: a=$a b=$b cookies=$cookies"; fail=1; fi
get -A "Googlebot/2.1" http://127.0.0.1:8080/;                       check "test on: bot still A, no cookie" a-home no
get -A "$UA" -b ab_variant=a http://127.0.0.1:8080/;                  check "test on: cookie a sticks" a-home no

write_conf 1 "a"
get -A "$UA" -b ab_variant=b "http://127.0.0.1:8080/?variant=b";      check "kill switch a beats cookie and ?variant" a-home no
get -A "$UA" http://127.0.0.1:8080/__ab; grep -q '"ab_force":"a"' "$T/body" && echo "ok   /__ab health" || { echo "FAIL health"; fail=1; }

exit $fail
