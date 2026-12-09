---
title: "Before naming anything in code, docs, Issues or Notes: the domain terms (Rule, Trigger, Event Source, Delay Window, ...)"
refs: [sources/screen-transit-core/SwitchOrchestrator.swift, sources/screen-transit-core/EventSource.swift]
---

screen-transit is a Bluetooth-triggered monitor input switcher for macOS. A device event
(e.g. a keyboard connecting or disconnecting) is matched against configured rules; each
matching rule commands an external display to change input over DDC/CI.

Use these terms in code, docs, Issues and Notes. Each _Avoid_ line lists words that mean the
same thing and should not be used.

**Rule**: One configured mapping from a device Trigger to an Input Switch on one display.
Identified by a unique name.
_Avoid_: mapping, binding, action

**Trigger**: The event kind a Rule fires on: `connect` or `disconnect`.
_Avoid_: event type

**Event Source**: A module that observes device events and reports (device, Trigger) pairs to
the Switch Orchestrator. Bluetooth is the only adapter today.
_Avoid_: watcher, listener, monitor

**Connection State**: The interface through which the Bluetooth Event Source reads whether a
watched device is currently connected. Adapters: IOBluetooth in production, a scripted fake
in tests.

**Switch Orchestrator**: The module that matches reported events against Rules and schedules
each matching Input Switch after the Delay Window.
_Avoid_: manager, controller, handler

**Input Switch**: One DDC/CI command (VCP 0x60) telling a display to change its input source.
_Avoid_: monitor command

**Input Switching**: The interface through which the Switch Orchestrator requests an Input
Switch. Adapters: the DDC module in production, a recording fake in tests.

**DDC module**: The Input Switching adapter that speaks DDC/CI over I2C via IOAVService
(Apple Silicon private API). Type name: `DDCService`.

**Delay Window**: The configured seconds between a Trigger event and executing its Input
Switch. Doubles as the debounce interval for Reconnection Storms.
_Avoid_: delay (alone), timeout

**Delay Scheduler**: The interface through which the Switch Orchestrator defers work by the
Delay Window. Adapters: a main-queue scheduler in production, a manual scheduler in tests.

**Reconnection Storm**: A rapid burst of connect/disconnect events from one device (wake,
range edge). Pending Input Switches are keyed per target (source, device, display), so every
Trigger for the same target within the Delay Window collapses to a single Input Switch: the
newest one. See `debounce-per-target`.

## Example dialogue

> **Dev:** When my keyboard flaps on wake I see two switches queued.
> **Expert:** For the same display? Then the newer one replaces the older one inside the
> Delay Window, even when one comes from the connect Rule and one from the disconnect Rule:
> that is the Reconnection Storm protection, keyed per target. Two Rules for different
> displays are independent: each schedules its own Input Switch.
> **Dev:** And where does the test rig for that live?
> **Expert:** At the Switch Orchestrator's seams: feed events in from a stub Event Source,
> drive the Delay Scheduler by hand, and assert what crossed Input Switching.
