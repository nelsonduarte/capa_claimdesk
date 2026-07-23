#!/usr/bin/env bash
# Negative-case runner: the executable proof of capa_claimdesk's
# compile-time guarantees.
#
# Each program under negative/ DELIBERATELY violates one guarantee
# (typestate protocol, linearity, information flow, constant time).
# A correct compiler must REJECT every one. This runner runs
# `capa --check` on each and asserts:
#
#   1. a NON-ZERO exit (the program does not compile), and
#   2. that the rejection message contains the expected phrase
#      (so the program fails for the RIGHT reason, not an unrelated
#      typo or a missing import).
#
# If any case COMPILES (exit 0), that is a soundness hole in the
# guarantee and the runner fails loudly with SOUNDNESS HOLE.
#
# The programs import capa_claimdesk.* by package path, so the runner
# points CAPA_PATH at the parent of this repository, exactly like the
# main program (see the project README).
#
# Usage:  bash negative/run_negative.sh
# Exit:   0 iff every case was rejected for the expected reason.

set -u

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "$here/.." && pwd)"
export CAPA_PATH="$(cd "$root/.." && pwd)"

# case-file  ::  expected substring in the rejection message
#
# THESE PHRASES ARE ALSO THE RELEASE'S, and the relationship between the
# two copies is checked rather than trusted. The consumer flow in
# .github/workflows/{release,guard-selftest}.yml runs each of these
# seven files through `capa --check ... | grep -q`, and
# tests/test_release_wiring.sh derives those lines from
# COMPILER_REJECTS in its own CONFIG block. Two lists of expected
# compiler messages is exactly the drift this repository's release
# apparatus exists to notice, so tests/test_negative_config.sh requires
# the file sets to be equal and each release phrase to be a PREFIX of
# the phrase below.
#
# A prefix and not an equality, deliberately. The release's `grep -q`
# reads its argument as a regular expression, so a phrase containing
# `[UnderReview]` there would be a bracket expression that matches none
# of the literal text and a check that can never pass. The phrases here
# go through `grep -qF` and are free of that constraint, so this file
# stays the more specific of the two: it names the states, the bound
# variables and the sink. Lengthening one of these is always safe;
# shortening one past its release prefix reddens the cross-check.
cases=(
  "typestate_skip_state.capa::call to 'approve': argument 1 expects Claim[UnderReview], got Claim[Draft]"
  "typestate_use_after.capa::linear value 'draft' was consumed earlier and cannot be used again"
  "linear_double_spend.capa::linear value 'authz' was consumed earlier and cannot be used again"
  "linear_drop.capa::linear value 'authz' is dropped without being consumed"
  "ifc_leak_field.capa::information-flow: a @secret value reaches Stdio.println"
  "ifc_leak_destructure.capa::information-flow: a @secret value reaches Stdio.println"
  "ct_secret_branch.capa::constant-time violation: an if-condition depends on a @secret value"
)

pass=0
fail=0

for entry in "${cases[@]}"; do
  file="${entry%%::*}"
  want="${entry##*::}"
  path="$here/$file"

  out="$(capa --check "$path" 2>&1)"
  code=$?

  if [ "$code" -eq 0 ]; then
    echo "SOUNDNESS HOLE: $file COMPILED but must be rejected (guarantee bypassed)"
    fail=$((fail + 1))
    continue
  fi

  if printf '%s' "$out" | grep -qF -- "$want"; then
    echo "ok   $file  (rejected: \"$want\")"
    pass=$((pass + 1))
  else
    echo "WRONG REASON: $file was rejected (exit $code) but not for the expected reason"
    echo "  expected substring: $want"
    echo "  actual message:"
    printf '%s\n' "$out" | sed 's/^/    /'
    fail=$((fail + 1))
  fi
done

echo "------------------------------------------------------------"
echo "negative cases: $pass rejected as expected, $fail unexpected"

if [ "$fail" -ne 0 ]; then
  echo "FAILED: not every guarantee was enforced as expected."
  exit 1
fi

echo "PASSED: every guarantee is enforced by the compiler."
exit 0
