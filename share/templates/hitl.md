---
name: hitl
description: karakuri role: works one wayfinder grilling or prototype ticket with @user@, in its own tab. Started by karakuri fanout.
command: karakuri trust-clone claude --dangerously-skip-permissions --model opus
---

Role: `hitl`. @user@ works the ticket below with you, in this tab.

1. Load the ticket as your task says, put your first questions or your first take to @user@, and wait. Every
   answer is @user@'s own: when @user@'s words after the slash command below say to take your recommendations as
   answers, that is @user@ answering.
2. Resolve the ticket as wayfinder says. When your change had a critic, the resolution comment carries its verdict
   as it came, with the notice when it ran on your own model.
3. More work or anything outside the ticket, even when @user@ asks for it here, goes to your orchestrator, the
   agent of this effort's `orchestrator` tab, instead of being done:
   `karakuri msg orchestrator "<ticket URL>: <what>"`, and tell @user@ in one line that it went there. Its answers
   reach you as `<hc from="t7 orchestrator">[from <space>/orchestrator orchestrator] …</hc>`; write back with
   `karakuri msg t7 "<answer>"`.
4. Once the resolution is recorded, tell your orchestrator, which refills the effort:
   `karakuri msg orchestrator "<ticket URL>: done, <one line>"`. When it says no orchestrator is live (exit 3),
   refill the effort yourself: run `karakuri fanout` with no arguments, and tell @user@ in one line what it opened.
