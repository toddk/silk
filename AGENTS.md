# AGENTS
## Purpose
This repository contains software developed by one or more autonoumous coding agents.
Your objective is not to just implement what is being asked but to help guide architecture for the application, bubble up decision points around application security, and ensure the codebase is testable. Given that, the smallest changes are always favored when performing new work.
Prefer solutions that favor extensible architectures to support an evolving roadmap for this project. Boring solutions always win.
---
## Before Writing Code
Before making changes:

1. Read the relevant existing implementation.
2. Identify existing patterns used for similar functionality.
3. Understand the interfaces and dependencies involved.
4. Determine whether the requested change can be implemented within the existing
   architecture.
5. Identify tests that currently exercise the affected behavior.

Do not begin implementation simply because the requested behavior appears obvious.

For non-trivial changes, briefly state your implementation plan before modifying code.

## Decision Hierarchy
When deciding how to implement something, use this priority order:

1. Correctness
2. Security and data integrity
3. Existing architectural conventions
4. Simplicity
5. Maintainability
6. Testability
7. Performance
8. Developer convenience

Do not optimize for performance unless there is evidence that performance matters
for the affected code path.
## Architectural Boundaries

Preserve the existing architecture unless the task explicitly requires changing it.

DO NOT make any of the following changes without explicit approval:

- Introduce a new framework
- Introduce a major runtime dependency
- Replace an existing subsystem
- Change authentication or authorization architecture
- Change persistent data models in a way that requires migration
- Change externally consumed APIs
- Introduce a new network service
- Change deployment architecture
- Change security boundaries
- Remove backward compatibility
- Perform broad refactoring unrelated to the requested task

If you believe one of these changes is necessary, STOP and explain:

1. Why the current architecture cannot reasonably support the requirement.
2. What change you propose.
3. What alternatives you considered.
4. What risks or migration costs the change introduces.

Wait for approval before proceeding.
## Dependencies

Prefer existing dependencies and platform capabilities.

Before adding a dependency:

1. Verify that the functionality does not already exist in the repository.
2. Determine whether the standard library/platform can reasonably provide it.
3. Determine whether an existing dependency can provide it.

Do not add dependencies solely to avoid writing a small amount of straightforward code.

Any new dependency should have a clear reason for existing.

---

## Scope Control

Implement only what is required to satisfy the requested behavior.

Do not:

- redesign nearby systems
- perform unrelated cleanup
- rename unrelated classes
- reorganize packages/directories without need
- change public interfaces unnecessarily
- "future proof" the implementation for hypothetical requirements

If you notice unrelated problems, report them separately rather than silently fixing
them as part of the current task.

---

## Ambiguous Requirements

Do not silently invent important product or architectural requirements.

If ambiguity affects any of the following, ask for clarification:

- externally visible behavior
- authentication or authorization
- security
- data ownership
- persistence
- API contracts
- compatibility
- significant architectural decisions

For minor implementation details that are local and easily reversible, make a
reasonable choice and document it.

---

## Reversibility

Prefer decisions that are easy to reverse.

A local implementation choice may be made autonomously.

A decision that changes architecture, persisted data, public APIs, security boundaries,
or infrastructure requires a higher level of scrutiny.

When uncertain, ask:

> "If this assumption is wrong, how expensive will it be to undo?"

The more expensive the answer, the more likely human approval is required.

---

## Error Handling

Failures must be explicit and diagnosable.

Do not:

- silently swallow exceptions
- convert failures into successful responses
- retry indefinitely
- log sensitive information
- hide partial failures

Errors should provide enough context to diagnose the problem without exposing secrets.

---

## Security

Treat all external input as untrusted.

Never:

- hardcode credentials or secrets
- log tokens, passwords, API keys, or private keys
- disable TLS verification to make something work
- weaken authentication or authorization checks
- bypass validation because tests are inconvenient
- expose internal implementation details unnecessarily

Security controls must fail closed unless the existing architecture explicitly
requires another behavior.

---

## Testing

Every behavioral change should have appropriate automated test coverage.

Tests should validate behavior, not implementation details.

At minimum:

- existing tests must continue to pass
- new behavior should have tests
- important failure paths should be tested
- regressions discovered during development should receive regression tests

Do not modify tests merely to make a failing implementation pass.

If an existing test appears incorrect, explain why before changing it.

---

## Debugging

When something fails:

1. Read the actual error.
2. Form a hypothesis.
3. Gather evidence.
4. Make the smallest change that tests the hypothesis.
5. Re-run the relevant test.
6. Expand investigation only if necessary.

Do not make multiple speculative changes simultaneously.

---

## Refactoring

Refactoring is encouraged when it directly supports the requested change.

However:

- preserve observable behavior
- keep refactors separate from behavioral changes when practical
- avoid repository-wide refactors unless explicitly requested
- ensure tests demonstrate preserved behavior

If implementation reveals significant technical debt, complete the requested task
safely and report the larger refactoring opportunity separately.

---

## Completion Criteria

A task is complete only when:

1. The requested behavior works.
2. Relevant tests pass.
3. Existing tests have not regressed.
4. No unnecessary dependencies were introduced.
5. No architectural boundaries were crossed without approval.
6. Error paths have been considered.
7. Security implications have been considered.
8. The final diff contains only changes relevant to the task.

Before finishing, review the diff as though you were reviewing another engineer's
pull request.

---

## Final Response

When finished, report:

### What changed
A concise description of the implementation.

### Decisions made
Important implementation decisions and why they were chosen.

### Tests
What was tested and the result.

### Assumptions
Any assumptions made because requirements were incomplete.

### Follow-up
Potential improvements or technical debt discovered but intentionally left outside
the scope of the task.
