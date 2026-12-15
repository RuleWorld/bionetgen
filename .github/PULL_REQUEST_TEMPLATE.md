## Summary

- **Bug issue addressed:** Fixes #
- **Scope:** Bug fix only, one issue / one subsystem per PR (new feature development belongs in [RuleWorld/BNG3](https://github.com/RuleWorld/BNG3)).

## Root Cause & Fix

<!-- Briefly explain the bug, why it occurs, and why this fix is minimal and safe. -->

## Verification Checklist

- [ ] This PR is strictly a bug fix (or test/maintenance fix) against existing BioNetGen 2.x functionality.
- [ ] Linked to an existing bug issue (`Fixes #<number>`).
- [ ] Added or updated minimal regression test(s) (e.g., under `tests/`) that **fail on `master`** and pass with this PR.
- [ ] `ctest --test-dir build -R "^bng2_" --output-on-failure` passes locally.
- [ ] If touching C++ / `Network3` / `src/` code: built and ran the relevant CTest / Catch2 targets locally.
- [ ] Checked affected validation models in `bng2/Validate/` for unexpected output changes.
