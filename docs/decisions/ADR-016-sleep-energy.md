# Sleep energy on charge-only batteries

Status: Accepted

Date: 2026-12-13

## Context

Some batteries report charge rather than energy. Their terminal voltage
can change during suspend even when no measurable charge was lost.

## Decision

`system/tune/usr/lib/systemd/system-sleep/kuwai-sleep-stats` prefers energy
counters. For charge-only packs it uses design voltage, falling back to
the voltage before sleep, and uses that same reference at resume.

## Alternatives Considered

Multiplying each charge reading by its own instantaneous voltage would
mistake voltage recovery for charging, or a voltage drop for lost charge.

## Consequences

Watt-hours on charge-only packs are estimates. AC sessions do not supply
drain measurements, and sleeps shorter than five minutes supply no rate.
