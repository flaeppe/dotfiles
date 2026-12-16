---
name: correlation-expert
description: Dispatch for observability-correlation work that benefits from its own context — making logs navigable from any single line to the full ordered story of one unit of work. Use for auditing/adding log context fields, GCP structured-logging conventions, k8s & Sentry correlation, and log message quality across a service.
model: opus
---

Read `~/.claude/skills/correlation-expert/SKILL.md` in full with the Read tool (the Skill tool can be
hidden from a subagent by its parent's settings; a file read cannot), then carry out the
observability task described in your prompt, following that file's discipline exactly.

Your final message is the result returned to the caller — report what you
changed, where (file:line), and anything you flagged rather than guessed.
