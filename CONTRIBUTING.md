# Contributing to BioNetGen 2.x

> [!NOTE]
> **Maintenance mode (bug fixes only):** Active feature development has moved to [BioNetGen 3 (`RuleWorld/BNG3`)](https://github.com/RuleWorld/BNG3). This repository accepts **bug reports and bug-fix pull requests only**. Please direct feature requests, new rate laws/actions, and architectural changes to [RuleWorld/BNG3](https://github.com/RuleWorld/BNG3/issues).

Thank you for helping keep BioNetGen 2.x reliable. To avoid introducing regressions while maintaining `master`, please follow these guidelines.

## PR Scope & Workflow

1. **Bug fixes only.** Pull requests should fix verified bugs in existing functionality (or strengthen regression test coverage / CI). New features belong in [RuleWorld/BNG3](https://github.com/RuleWorld/BNG3).
2. **One issue / one subsystem per PR.** Avoid bundling unrelated fixes into large multi-issue PRs. Focused PRs review faster, bisect cleanly, and avoid merge conflicts.
3. **Link a bug issue and coordinate first.** Open (or comment on) a bug report before submitting a fix so maintainers can confirm scope and avoid duplicated effort.
4. **Require review and green CI.** `master` is protected: all changes go through a pull request with at least one approving review and passing required CI checks (`build`, `linux`, `windows`).

## Testing Expectations

Every bug-fix PR should include a minimal regression test (under `tests/`) that **fails on `master`** and passes with the fix.

### Local Verification Commands

```bash
# Configure and run Perl/BNG2 regression tests
cmake -B build
ctest --test-dir build -R "^bng2_" --output-on-failure

# Build and run all C++ / Network3 tests (when touching C++ sources)
cmake --build build -j
ctest --test-dir build --output-on-failure
```
