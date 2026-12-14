# Plan: a firewall application (idea, not started)

Status: idea agreed on 2026-12-14, for later (after Sismographe 0.2). Nothing is written, no name chosen.

## What it is

Settings > Firewall (`fili-firewall`, nftables) decides what may come **in**. This application would also decide what may go
**out**, program by program, in the spirit of Little Snitch on the Mac. Sismographe says who uses the network; this one
says who may.

It came from a question about Sismographe: "how can I be sure that an application did not send personal data to some
site?" A log of the sites was considered and dropped: names of hosting companies say little, it is read once the data has
left, it would keep a sensitive list, and the content is encrypted anyway. Refusing is a guarantee, a log is not.

## Steps

1. **No network**, one switch per application (allowed, refused). Tried first on one that should not need it (Épreuve),
   after checking what it loses.
2. **The application**: the incoming rules of the Settings page and the outgoing ones in one window; the Settings page
   keeps the main switch and opens it.
3. **Finer rules**: local network only, chosen sites only.
4. **Ask at the first connection** (once, always, never). The last step: it is the costly one and the tiring one.

## To settle before writing code

- How a program is recognised: its name can be taken by another one, its path changes with a script or an interpreter.
- How to refuse: an eBPF program on the root cgroup (like the counter of Sismographe, nothing resident) is enough for
  steps 1 to 3 in principle. To ask, the connection has to wait for an answer: a queue (nfqueue) and a resident service
  running as root, to weigh against the resource rules.
- Rules by site: the kernel sees addresses, not names, and many sites share the same address.
- What a program started by another one inherits (`curl` run by an agent, a helper of the browser).
- OpenSnitch does this on Linux: look at it first (weight, packaging for Void), and write our own only if it does better.

## Limits to tell the user

- A refused application can still ask another one, the browser for instance, to open an address.
- An application that is allowed can send anything to the sites it may reach.
- A program running as root can remove the rules.
- A refusal must be visible, or an application looks broken for no reason.
