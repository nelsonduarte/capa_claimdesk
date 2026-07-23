#!/usr/bin/env bash
#
# TIE THE RELEASE'S SEVEN NEGATIVES TO negative/run_negative.sh's SEVEN.
#
# WHY THIS EXISTS. This repository now states the same seven facts twice.
# negative/run_negative.sh is the developer-facing runner and predates
# everything else here; COMPILER_REJECTS in tests/test_release_wiring.sh
# is what obliges the consumer flow in both workflows to carry a line per
# fixture. Two lists of expected compiler messages, in two files, is
# exactly the drift this repository's release apparatus exists to notice,
# and it drifts in the direction that costs nothing to anyone until it
# matters: change a fixture, update the runner because that is the one
# you run by hand, and the release goes on asserting the old message
# about a file that no longer produces it.
#
# WHAT IT REQUIRES, and why it is a PREFIX rule rather than an equality.
#
# The two lists cannot be byte-identical, and the reason is mechanical.
# The shared body of test_release_wiring.sh requires the flow to spell
# each negative as `capa --check <file> 2>&1 | grep -q "<phrase>"`, and
# `grep -q` reads its argument as a REGULAR EXPRESSION. The typestate
# message contains `Claim[UnderReview]`, which as a regex is a bracket
# expression matching one character out of `Undero...`, so it matches
# none of the literal text and the check could never pass. The runner
# uses `grep -qF` and has no such constraint.
#
# So the runner keeps the longer, more specific phrase, the release keeps
# a regex-safe PREFIX of it, and this file holds the two ends together:
#
#   1. the two file sets are equal, so neither can gain or lose a fixture
#      alone;
#   2. every release phrase is a prefix of the runner's, so the runner is
#      never the weaker of the two;
#   3. every release phrase is free of regex metacharacters, so no line
#      in the flow can be a check that cannot pass;
#   4. every named fixture exists on disk.
#
# Rule 2 is the one with teeth: shortening a runner phrase past its
# release prefix reddens here, and lengthening either is always safe.
#
# Deliberately grep and awk based, needing nothing installed, like the
# shared checks it sits beside. `capa test` runs the .capa files in
# tests/ and ignores this one.
#
#   bash tests/test_negative_config.sh

set -uo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WIRING="${REPO_ROOT}/tests/test_release_wiring.sh"
RUNNER="${REPO_ROOT}/negative/run_negative.sh"

PASS=0
FAIL=0

ok() { PASS=$((PASS + 1)); printf 'ok   %s\n' "$1"; }
no() { FAIL=$((FAIL + 1)); printf 'FAIL %s\n' "$1"; }

for f in "${WIRING}" "${RUNNER}"; do
  if [ ! -f "${f}" ]; then
    echo "FAIL: ${f} not found" >&2
    exit 1
  fi
done

# --- the release's list -------------------------------------------------
#
# Taken by evaluating the one assignment line. That is safe here for a
# reason that is checked elsewhere rather than assumed:
# tests/test_shared_regions.sh applies a character-class grammar to the
# whole CONFIG region and refuses anything that is not a comment or a
# single-line assignment of allowlisted characters, and `$`, a backtick,
# `;`, `&`, `|`, `<` and `>` are in none of its classes. If that check is
# red this one's input is untrustworthy, which is why both run on every
# push.
COMPILER_REJECTS=()
REJECT_LINE="$(grep -c '^COMPILER_REJECTS=' "${WIRING}")"
if [ "${REJECT_LINE}" != "1" ]; then
  no "tests/test_release_wiring.sh assigns COMPILER_REJECTS exactly once (found ${REJECT_LINE})"
  printf '\n%s passed, %s failed\n' "${PASS}" "${FAIL}"
  exit 1
fi
ok "tests/test_release_wiring.sh assigns COMPILER_REJECTS exactly once"
eval "$(grep '^COMPILER_REJECTS=' "${WIRING}")"

# --- the runner's list --------------------------------------------------
#
# Read out of the `cases=( ... )` array by line, rather than by sourcing
# the runner, which would run seven compiles as a side effect of a static
# check.
runner_cases() {
  awk '
    /^cases=\(/ { in_c = 1; next }
    in_c && /^\)/ { in_c = 0 }
    in_c { print }
  ' "${RUNNER}" \
    | sed 's/^[[:space:]]*"//; s/"[[:space:]]*$//' \
    | grep -v '^[[:space:]]*$'
}

RUNNER_CASES="$(runner_cases)"
RUNNER_COUNT="$(printf '%s\n' "${RUNNER_CASES}" | grep -c '::' || true)"

check_count() {
  if [ "${#COMPILER_REJECTS[@]}" -eq "${RUNNER_COUNT}" ]; then
    ok "both lists name the same number of fixtures (${RUNNER_COUNT})"
  else
    no "the lists differ in size: the release names ${#COMPILER_REJECTS[@]}, the runner ${RUNNER_COUNT}"
  fi
}
check_count

# --- file sets ----------------------------------------------------------
#
# The release names each fixture with its `negative/` prefix, because its
# paths are relative to the project root; the runner resolves them against
# its own directory. The prefix is stripped here so the two are comparable,
# and a release entry that is NOT under negative/ is an error rather than
# something to strip silently.

release_files() {
  local pair key
  for pair in ${COMPILER_REJECTS[@]+"${COMPILER_REJECTS[@]}"}; do
    key="${pair%%=*}"
    printf '%s\n' "${key}"
  done | sort
}

runner_files() {
  printf '%s\n' "${RUNNER_CASES}" | sed 's/::.*//' | sort
}

BAD_PREFIX=""
while IFS= read -r f; do
  [ -n "${f}" ] || continue
  case "${f}" in
    negative/*) ;;
    *) BAD_PREFIX="${BAD_PREFIX}${f} " ;;
  esac
done <<EOF
$(release_files)
EOF
BAD_PREFIX="${BAD_PREFIX% }"
if [ -z "${BAD_PREFIX}" ]; then
  ok "every release fixture is under negative/"
else
  no "release fixtures outside negative/, which the runner cannot see: ${BAD_PREFIX}"
fi

RELEASE_SET="$(release_files | sed 's|^negative/||')"
RUNNER_SET="$(runner_files)"

if [ "${RELEASE_SET}" = "${RUNNER_SET}" ]; then
  ok "the release and the runner name the same seven fixtures"
else
  no "the two lists name different fixtures"
  printf '     release: %s\n' "$(printf '%s' "${RELEASE_SET}" | tr '\n' ' ')"
  printf '     runner : %s\n' "$(printf '%s' "${RUNNER_SET}" | tr '\n' ' ')"
fi

# --- per-fixture: existence, the prefix rule, regex safety --------------

runner_phrase() {
  # First match wins; the file sets are compared above, so a name with no
  # entry here has already been reported.
  printf '%s\n' "${RUNNER_CASES}" | awk -v f="$1" -F '::' '$1 == f { print $2; exit }'
}

# A phrase the flow will hand to `grep -q` must contain no character that
# a basic regular expression reads as syntax. `.` is deliberately NOT in
# this set: it matches any character INCLUDING the literal dot, so a
# phrase containing one is over-permissive but still matches, and
# excluding it would ban the compiler's own `Stdio.println`.
REGEX_META='[][*^$\\]'

for pair in ${COMPILER_REJECTS[@]+"${COMPILER_REJECTS[@]}"}; do
  key="${pair%%=*}"
  case "${pair}" in
    *=*) phrase="${pair#*=}" ;;
    *)   phrase="" ;;
  esac
  base="${key#negative/}"

  if [ -f "${REPO_ROOT}/${key}" ]; then
    ok "${key} exists on disk"
  else
    no "${key} is named by the release and is not on disk"
  fi

  if printf '%s' "${phrase}" | grep -qE -- "${REGEX_META}"; then
    no "${base}: the release phrase contains a regex metacharacter, so its grep -q could never match"
    printf '     phrase: %s\n' "${phrase}"
  else
    ok "${base}: the release phrase is regex-safe"
  fi

  full="$(runner_phrase "${base}")"
  if [ -z "${full}" ]; then
    no "${base}: the runner declares no expected phrase for it"
  elif [ -z "${phrase}" ]; then
    no "${base}: the release declares no expected phrase for it"
  elif [ "${full#"${phrase}"}" != "${full}" ]; then
    ok "${base}: the release phrase is a prefix of the runner's"
  else
    no "${base}: the release phrase is NOT a prefix of the runner's, so the two describe different failures"
    printf '     release: %s\n' "${phrase}"
    printf '     runner : %s\n' "${full}"
  fi
done

printf '\n%s passed, %s failed\n' "${PASS}" "${FAIL}"
[ "${FAIL}" = "0" ]
