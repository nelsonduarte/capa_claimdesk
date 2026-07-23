#!/usr/bin/env bash
#
# BOUND THE `allow_unknown` WAIVER IN capa.toml TO THE THREE
# DEPENDENCIES IT WAS WRITTEN FOR.
#
# WHY THIS EXISTS. capa fails closed on a dependency it cannot read: a
# package directory with no capa.toml has no derivable authority, and an
# unanalyzable subtree cannot be proven within any ceiling. Three of this
# package's six runtime dependencies are in that state at their pinned
# tags (capa_cli, capa_log, capa_datetime), so without a waiver
# capa_claimdesk could declare no ceiling at all, not even over
# money.capa, which imports nothing.
#
# `[capabilities].allow_unknown = true` waives that failure. It waives
# it GLOBALLY and PERMANENTLY, which is the part worth guarding: the
# next dependency added without a manifest, or an existing one that
# loses its manifest in a re-pin, is absorbed silently and the ceiling
# goes on printing "OK - every declared capability ceiling holds" over a
# subtree nobody analyzed. That is a check that passes having inspected
# less than it did yesterday, with no diff anywhere to show it.
#
# So the waiver's SCOPE is recorded here as data and compared against
# the installed tree. Three names, and any change in either direction is
# a red release:
#
#   * a fourth manifest-less dependency appears  -> the waiver grew
#   * one of the three gains a capa.toml         -> the waiver shrank,
#     and the ceiling can be narrowed, which is a change worth making
#     deliberately rather than leaving as a stale comment
#
# It reads the INSTALLED vendor tree rather than the manifest, because
# the manifest cannot say whether a dependency carries a capa.toml; only
# the fetched bytes can. Run it after `capa install` and from the
# project root. The release and the self-test both run it there, one
# line after `capa install`.
#
#   bash tools/check_waiver_scope.sh
#
# Exit 0 iff the installed set of manifest-less dependencies is exactly
# the recorded one.

set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# The recorded scope, one name per line, sorted. Everything this file
# asserts is this list; keep it sorted so the comparison is textual.
EXPECTED="capa_cli
capa_datetime
capa_log"

if [ ! -f "${ROOT}/capa.toml" ]; then
  echo "ERROR: ${ROOT}/capa.toml not found; run this from the project root" >&2
  exit 1
fi

# Fail closed on a missing vendor tree rather than reporting an empty
# set as agreement. "capa install has not run" and "no dependency lacks
# a manifest" are opposite facts and must not produce the same exit.
if [ ! -d "${ROOT}/vendor" ]; then
  echo "ERROR: ${ROOT}/vendor does not exist; run \`capa install\` first" >&2
  echo "       an absent vendor tree is not evidence that the waiver is unchanged" >&2
  exit 1
fi

# The waiver is about RUNTIME dependencies. capa_test is a
# dev-dependency, resolved only when this repository is the install root,
# and it does carry a manifest; it is excluded by name so that a future
# dev-dependency without one cannot be read as a runtime regression.
DECLARED="$(awk '
  /^[[:space:]]*\[dependencies\./ {
    line = $0
    sub(/^[[:space:]]*\[dependencies\./, "", line)
    sub(/\][[:space:]]*$/, "", line)
    print line
  }
' "${ROOT}/capa.toml" | sort)"

if [ -z "${DECLARED}" ]; then
  echo "ERROR: capa.toml declares no [dependencies.*]; the waiver describes nothing" >&2
  exit 1
fi

MISSING=""
ABSENT=""
while IFS= read -r dep; do
  [ -n "${dep}" ] || continue
  if [ ! -d "${ROOT}/vendor/${dep}" ]; then
    ABSENT="${ABSENT}${dep} "
  elif [ ! -f "${ROOT}/vendor/${dep}/capa.toml" ]; then
    MISSING="${MISSING}${dep}
"
  fi
done <<EOF
${DECLARED}
EOF

if [ -n "${ABSENT}" ]; then
  echo "ERROR: declared dependencies are not vendored: ${ABSENT% }" >&2
  echo "       run \`capa install\` before this check" >&2
  exit 1
fi

ACTUAL="$(printf '%s' "${MISSING}" | sed '/^$/d' | sort)"

if [ "${ACTUAL}" = "${EXPECTED}" ]; then
  echo "OK: the allow_unknown waiver still covers exactly the recorded three:"
  printf '%s\n' "${EXPECTED}" | sed 's/^/      /'
  exit 0
fi

echo "ERROR: the set of dependencies with no capa.toml has changed." >&2
echo "       capa.toml's [capabilities].allow_unknown waives the fail-closed" >&2
echo "       rule for ALL of them, so this set is the waiver's real scope." >&2
echo "  recorded:" >&2
printf '%s\n' "${EXPECTED}" | sed 's/^/      /' >&2
echo "  installed:" >&2
if [ -z "${ACTUAL}" ]; then
  echo "      (none)" >&2
else
  printf '%s\n' "${ACTUAL}" | sed 's/^/      /' >&2
fi
echo "" >&2
echo "       If the set GREW, a new dependency's authority is now unprovable" >&2
echo "       and the ceiling says less than capa.toml claims it does." >&2
echo "       If it SHRANK, the waiver is wider than it needs to be; narrow" >&2
echo "       this list and re-read the [capabilities] note in capa.toml." >&2
exit 1
