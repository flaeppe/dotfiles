---
name: test
description: Use when writing, reviewing, structuring, or updating tests in any language - covers test design philosophy, naming, organization, the valid_data pattern, fixtures, assertions, what to inject, and updating repeated test code (assertions, setup, mocks)
paths:
  - "**/*_test.go"
  - "**/test_*.py"
  - "**/*_test.py"
  - "**/conftest.py"
  - "**/*.{test,spec}.{ts,tsx,js,jsx}"
  - "**/.claude/anchors/test/README.md"
---

# Testing

**Readability is religion.** Tests are documentation. Optimize for reading, not writing.

Shape of a test: valid data → minimal modification → execute → assert outcome. Keep bodies small; extract complexity into reusable patterns.

Language mechanics: `golang-test`, `pytest`, `vitest`, `jest`.

### Testing
- Write tests for new functionality when a test framework exists; integration over unit
  tests for business logic.
- Don't mock. Inject at the component level — a client, a gateway, a service that may own
  a database — never the database itself: business logic runs against the real one so
  transactions stay real. A 1:1 interface over queries is a mock.
- A test written for a fix must fail without it: revert the fix once and watch it go red.
- A fix's failing case joins the nearest test of that behaviour, as a row or an assert;
  a new test only when none exists.
- Test behaviour, not content: an expected value copied from the source (a row, a string,
  a config value) is a change detector — read the artifact instead.

## The lines

The builder writes by these and a reviewer judges by the same lines.

1. **Assert what a user of the code observes.** An expected value copied from source, config or prose is a pin; derive the list or fail at runtime. Configuring a library (init options, an event filter) owes no test: it asserts the library's behaviour.
2. **Take the earliest rung that serves the assertion.** Every file a test writes, process it starts and network call it makes is paid on every run of the whole suite. Each step down needs a one-line reason in the test, a comment shaped like a lint suppression's.
   1. No I/O: the code takes and returns values or bytes (a render's build step returns the page; assert on it).
   2. In memory: a fake behind the seam the code already takes (`fstest.MapFS`, a buffer or `io.Writer`, an in-memory fs or store, a fake process runner, an in-process fake of a service).
   3. Shared and read-only: a fixture built once per test binary or checked in (`testdata`, `embed`, one git repo built in `TestMain`), read in place through `fs.FS`, the test's own changes as an in-memory overlay. A copy per test is rung 4.
   4. Real disk, process or network, per test: only when that boundary is the behaviour under test (atomic rename, permissions, symlinks, fsync, real git or CLI behaviour), or no seam exists yet. The reason then names the missing seam; adding the seam beats the write.
3. **A log line is not behaviour.** Assert the return, the state or the published message. Only code whose subject is logging (a logger, a formatter, redaction) may assert log content. A decision whose only trace is a log line is a design hole: return it as a value, then assert that.
4. **A new case is a row or an assert in the nearest test of that rule.** A new test only for a new rule.
5. **No real sleeps and no real-clock waits.** Code that waits takes its clock and sleep as parameters; the test passes an instant one (`0`). Any wait in a test takes its deadline from the test. Code that reads "now" takes it injected too, and the test passes a fixed instant: `time.Now()` inside logic is a test that fails once its fixture dates age.
6. **No package-global swaps.** Inject the dependency, so tests can run in parallel.
7. **A child process gets an explicit environment**, never the inherited one (`os.Environ()`).
8. **Fixtures are made up.** No paths from this machine, no copies of live state, no names that resolve to a real target (`fake-ctx`, `registry.invalid`). A value copied in to reproduce a bug is fine.
9. **A skip names the condition that lifts it.** A test that never runs is deleted.
10. **A general-purpose helper lives once.** File write and read, tree builders, output capture and fake executables come from the module's shared test-support package; a test file declares no copy, and a change that edits a file holding a copy switches it.
11. **A helper has no test of its own.** Its callers' tests cover it; only a contract suite running the real and the fake side by side tests support code.

A brief or Done when that asks for a test may name the assert it needs, never an expected literal or list.

## Core Principles

1. **No mocking libraries.** Inject components (clients, gateways, services) with fakes or stubs. The database is not such a component: tests run against a real one, and a 1:1 interface over queries is a mock in disguise.
2. **Broader tests preferred.** Cross-boundary tests cover more ground with less knowledge of internals.
3. **Minimal test bodies.** valid → modify → run → assert.
4. **Tests don't know internals.** Input → expected outcome.
5. **No redundant coverage.** If a cross-boundary test covers it, cut the unit test; when one change breaks 15 tests, there is overlap.
6. **A breaking test points at what broke.**

## Assertions

- **Whole value, not the ways it could differ.** A chain of `!=` checks passes on every failure the author did not think of. Compare whole value to whole expectation and print both sides (`golang-test` has the form).
- **Static expected values.** Written into the assertion or set once beside it, taken from the requirement, contract or a worked example. Never computed by the code under test or read from the constants it uses: `limit + 1` moves with the limit, `want := fee(amount)` passes on any fee. Where a value is meant to change, one test pins it to its bound (`setting <= 30`).
- **Which rows, not how many.** A count of two passes with one row stored twice and one dropped. Compare identifying values as an unordered match (`assert.ElementsMatch`, sorted ids, `toEqual`). Where the number is the behaviour (page size, cap), the count is the assertion.
- **Which error, not that one happened.** Assert the error you forced (`ErrorIs`/`ErrorContains`, `pytest.raises(X, match=...)`, `toThrow(message)`); a bare "an error" also passes when an earlier step fails first.
- **An expected failure needs a sibling.** `it.fails` and `xfail` pass on any failure, including a crash in setup. Pair one with a plain test on the same fixture asserting the run reached the point where the defect lives.
- **Each branch** of a switch, skip path or router gets a case asserting that branch's own result: a row when inputs vary one rule, an assert when the same scenario has another outcome, a new test only for a different rule. A coverage report finds branches no test enters.
- **A repeated assertion is weighed at scale.** Two tests sharing one is nothing; fifteen going red for the same shared thing is a readability cost. Past that, assert the shared thing once and let the others assert their own.
- **Round-trip the serialised form.** A value built and asserted on its fields checks the constructor. Serialise, parse the bytes back through the consumer's own validator, and assert on what comes out. Run a generated schema against the producer's output in the producer's CI.
- **Asserting that two hand-kept lists agree is a second registry.** Declare the set once and derive the rest; a missing entry fails where it is read. Spot it: a `TestEvery…` looping over a literal. Would a runtime bug turn it red, or only a missing row?

## Fixtures and Setup

- **Keep the stack whole.** A harness that omits one production layer (auth, usually) lets a test assert an outcome that layer would have decided. Seed one principal per role, picked by name; assert a middleware once, at its declaration.
- **Start from the existing fixture.** Wrap a close one rather than rebuild; a hand-rolled copy drifts from production.
- **Share what tests read, never what they mutate.** A reset at the end of a test is the tell. Each test seeds rows under an identity of its own and asserts only on those; generate parallel data up front. A test never depends on another action having already happened.
- **Setup that runs the code under test shares its fate.** When the rule changes, the scenario silently changes too. Reach state through a seeder or literal rows; where setup must drive the rule, assert the precondition inside it.
- **A case spells out its data.** Inline the literal; a merged dict or a flag plus `if` makes the reader run it in their head. The value an assertion turns on belongs in the case, even when other setup is shared.
- **Load a dependency's state in bulk.** One round trip per step for every test is the cost (one `git` call per commit, one insert per row). Use the bulk form (import stream, multi-row insert, fixture file) and keep one equivalence test against the step-by-step path. Count round trips per test, not suite time.
- **Self-cleaning temp state.** A temp file or directory is rung 4 of line 2 and carries its reason. It deletes itself when the test ends, whether it passes or fails (`NamedTemporaryFile`, `tmp_path`, `t.TempDir()`); nothing is left in the shared temp directory.
- **A test reads only what its own land gates.** A file owned by another module or repo, reached by symlink, a relative path out of the tree or a checked-in copy, turns red on changes this merge never ran.
- **No schema change in a test.** No `CREATE`/`ALTER`/`DROP`, no migration of its own: a schema a test needs is a migration. Force a failure by injecting a failing component, not by renaming a table. A harness applying the migrations in setup is fine.
- **Personal identity numbers** come from the issuing authority's published test list. A made-up number that passes the checksum can belong to a real person.

## Helpers and fakes

- **Look first, delete dead.** Search for an existing helper before writing one. A helper with no caller is deleted; one used once and over about 15 lines is inlined.
- **A fake is smaller than what it fakes.** A fake that re-implements production logic is a second implementation: keep it smaller than the original, give it a contract suite, and name that suite beside the fake or its support package.
- **A script fake is written once and checked.** A `#!/bin/sh` fake executable is written by the shared fake-executable helper, and checked against the real tool wherever the wrapper depends on the shape of its output.

## What to inject

- **A dependency the code only uses** (a spawned client, an HTTP service, a vendor SDK, the file system) enters through an injected seam named for the question the code asks ("what did the repository hold at revision R"), never the dependency's call shape (argument list, request path, file path). The real and the in-memory implementation pass one shared contract suite; that is the only place the real dependency runs for code that only uses it.
- **Where the code's job is the tool**, run the real one, as with a database.
- **A tool that needs a login or network** but whose wrapper is under test: an executable script of that name first on `PATH`, so exit status, stdout, stdin and working directory cross a real process boundary.
- **A tool that can act on real systems** has fixtures that name nothing real (line 8).
- **A limit is asserted by injecting it small** (batch size, page size, cap), so a few items cross it. A wait is a limit too (line 5).
- **A concurrency test needs a rendezvous, not a sleep.** The interleaving is the input: a barrier forces an overlap, hold-and-release proves a lock. Timing tests are tests of how busy the machine is.
- **A cross-layer outcome is pinned from the outermost layer**, with only external clients injected and the router included, so the test shows which way an item went, including that nothing was sent. Across an outbox or queue, hand each emitted message to the router production consumes it with, never to the handler it should reach.

## Proving a test works

- **Break it once.** Break the code the way the test claims to guard against and watch it go red. For a fix, write the regression test first and watch it reproduce the bug; where the test came after, revert the fix once. Property tests need it most: when every generated input is overwritten before the assertion, no draw can fail.
- **Mutation testing** is for the exceptional case, run on a schedule, never in the merge path.
- **Pin before moving.** Logic without tests that moves to a new entrypoint is pinned on the old one first, so the move changes no assertion. A difference found later is restored, not documented.

## Naming Convention

```
test_<verb>_<what>[_<condition>]
```

| Category | Verbs | Example |
|----------|-------|---------|
| Happy path | `can_` | `test_can_parse_valid_input` |
| Output | `returns_` | `test_returns_error_for_invalid_id` |
| Validation | `rejects_`, `errors_on_` | `test_rejects_negative_balance` |
| Rules | `allows_`, `requires_` | `test_requires_email_for_signup` |
| Behavior | `stops_`, `does_not_` | `test_does_not_retry_on_auth_failure` |

The name tells you what the test verifies without reading the body. **Rename a test whose fixture now takes another path**: when a behaviour change sends an unchanged fixture down a new path and the test stays green, rename it to the path it now pins (the old name is a stale claim), and give the old path, if it still exists, a test of its own.

## The valid_data Pattern

A function returns a **complete, valid payload**; boundary tests modify it minimally.

```python
def valid_data() -> dict[str, Any]:
    return {"email": "user@example.com", "balance": 1000, "status": "active"}


def test_rejects_negative_balance():
    data = valid_data()
    data["balance"] = -1  # Single modification

    result = process(data)

    assert result.rejected
    assert result.reason == "Balance must be positive"
```

Assert what the test verifies, not prerequisites or intermediate state. Several assertions are fine on a complete object (happy path).

## Test Organization

The unit of organization is the **behavioral scope**, not the source file. For broader tests the unit is the business capability at a chosen altitude; each capability gets its own suite.

**One-sentence scope rule:** write the file's scope as one sentence; every test must obviously belong. "And" means two scopes: split.

**Change-axis rule:** tests that break for the same *kind* of change share a file. `rejects_negative_amount` and `rejects_zero_amount` are one axis; `can_place_order` and `can_view_order_history` are two, even when both touch `OrderService`.

**When to split:** rules govern growth, not retroactive re-cutting. Split when one axis has its own fixtures, helpers or setup the rest does not use. Navigability splits (happy vs. failure) come after scope is tight.

**One rule per test:** rows vary the inputs, asserts check the outcomes of the same arranged state. A case that needs its own arrange step, or whose assert belongs to a second rule, is a second test; folded in, one test fails for two reasons and names neither.

**Two levels of one rule become the broader one:** when a helper's test and a command's test assert the same rule from the same fixture, keep the command's and delete the helper's, unless the helper has an input the command never sends.

Order inside a file: happy paths, boundary/validation, error handling, edge cases.

Poor organization: one change breaks tests across unrelated directories; no way to find a feature's tests; duplicate coverage; the same domain split into "unit" and "integration".

## Parametrization

Parametrize when variations are small and readable, the logic is identical, and IDs can be meaningful. Use separate tests when the input is large, each case needs different setup or assertions, or the IDs would be bare indexes. Always generate descriptive IDs: `test_validates[missing_email]`, not `[1]`.

## Updating Repeated Test Code

When an assertion, setup or double repeats across tests: update ONE test, run it, then apply to the rest (`replaceAll` for identical changes, individual edits for similar ones). Updating all N first means N edits, N runs and N fixes when the change is wrong. "Simple string replacement", "all tests are the same" and "already verified manually" are the excuses this rule exists for.

## Test Infrastructure Awareness

- Prefer programmatic fixtures over large JSON files; if external data is needed, structure it for selective loading.
- Design the database setup for parallelization: no shared mutable state.
- Keep collection fast: no dynamic test generation at import time.
- Organize so subsets run independently (by domain, speed, integration level).

## Writing and Revising

With no target given, revise the test files added or changed against the base branch, including staged and unstaged changes. Before writing or accepting tests as complete, map what each covers: two tests that break for the same reason are one too many. When revising, flag overlap and remove or merge; ten focused tests beat forty that mostly overlap. Report the tests written or revised with `file:line`, what you ran, and the overlap you removed.

## Anti-patterns

| Don't | Why |
|-------|-----|
| Docstrings repeating test names | Redundant noise |
| Mock libraries | Use DI + test doubles |
| Asserting on logs | Assert business outcomes |
| Expected value copied from source | Pins the code to itself |
| Swapping integration for unit tests | Don't trade coverage for control |
| Large JSON fixture files | Hard to understand and load selectively |
| Removing broader tests for narrow ones | Loses coverage, adds noise |
