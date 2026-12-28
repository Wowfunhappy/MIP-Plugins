# WFH Automator

A MIP plugin with two fixes for Automator on OS X 10.9.5:

- **Show in Finder shows your file.** Right-click a file in an action's Results
  and choose Show in Finder, and Finder reveals that file instead of the action.
- **Workflows don't hang when several start at once.** Two workflows starting at
  the same time can otherwise stop every workflow on the machine until
  Automator Launcher is killed.

The first is in `ResultsFix.m` and runs in Automator, the second is in
`LauncherFix.m` and runs in Automator Launcher. `WFHAutomator.m` installs the one
that belongs to the app it is loaded into.

## Building & installing

```
./Build.sh
sudo ditto build/WFHAutomator.bundle /usr/share/mip/Bundles/WFHAutomator.bundle
killall "Automator Launcher"
```

`Build.sh` only builds, into `build/WFHAutomator.bundle`. Quit and reopen
Automator to load the plugin there. MIP loads it into Automator Launcher when the
Launcher starts, and the next workflow starts it again after `killall`. No log
out is needed.

## Show in Finder

### The problem

The Results pane of an action has no contextual menu. A right-click on a result
travels up the responder chain to `-[AMActionView rightMouseDown:]`, which pops up
the menu of the whole action, and Show in Finder in that menu always reveals the
action's own bundle in `/System/Library/Automator`.

### How it works

The plugin works out which results are under a right-click and, while the menu is
up, has `-[AMActionView showInFinder:]` reveal those.

* It works for any kind of file or folder, in the icon and the list view.
* Clicking a result that is part of a selection reveals the whole selection.
* If the file has been moved or deleted, Automator beeps.
* Results that are not files, such as text, leave the menu to the action. So do
  right-clicks elsewhere on the action, and Action > Show in Finder in the menu
  bar.
* Results that only another app can turn into a file, such as the `document file`
  references that AppleScripts get from Finder, count as not being files.
* The plugin does not change the text view of the Results pane.

Both methods are swapped only if they have the signatures the replacements are
written for.

### Verifying

```
./tests/run.sh
```

The tests show a workflow in Automator.framework's own views, in a window that is
never on screen, and right-click the results. They cover paths, file URLs,
aliases and text, results that are not files, missing files, selections, a
filtered list, the action's header and the menu bar command. With `WFH_STOCK=1`
set, `build/RuntimeTests` leaves the plugin out, and the checks for files fail.

## Simultaneous workflows

### The problem

`automator "Some.workflow"` involves three processes, not one: the `automator`
command, an `Automator Runner` spawned for that run, and `Automator Launcher` —
a single, system-wide broker that every Runner checks in with over Distributed
Objects before its workflow is allowed to run. The check-in call has no timeout,
so whatever happens to the Launcher happens to every workflow on the machine.

Two things break it.

**A deadlock.** `-[AMLauncher workflowRunner...]` callbacks arrive on a
Distributed Objects thread and hand their work to the main queue with
`dispatch_barrier_sync` — safe from a background thread, fatal from the main
thread. While one callback's main-queue block makes a synchronous Distributed
Objects call, it spins a nested run loop, and that nested run loop delivers the
next Runner's callback *on the main thread*. Its `dispatch_barrier_sync` waits
for a main queue the outer block still occupies, and both wait forever. Two
workflows starting within about a second of each other are enough.

**A crash.** When a Runner's connection drops, `-[AMLauncher connectionDied:]`
removes the runner's entry with `-removeObject:`, which compares the stored
dictionaries using `-isEqual:`. Those dictionaries hold the Runner's distant
object, so the comparison is sent over the connection that just died and raises
`NSInvalidReceivePortException`. Nothing catches it and the Launcher aborts.

Either way the Launcher is gone or wedged, every later run blocks in
`-[AMApplicationStub connectToLauncher]`, and stuck `automator` and
`Automator Runner` processes pile up — dozens of them, for days — until
something kills the Launcher. Workflows queued behind it never run at all.

### How it works

In Automator Launcher, the plugin does four things:

* **Keeps the callbacks off the main thread.** Each `workflowRunner...` callback
  is forwarded straight to the original implementation when it arrives on a
  background thread, which is the common case. When one arrives on the main
  thread it runs the original on a serial background queue instead and returns,
  so the nested run loop keeps turning and the barrier never waits on the thread
  it needs. The queue is serial, so callback order is preserved.
* **Answers dead-connection comparisons locally.** `-removeObject:` compares the
  stored dictionaries with `-isEqual:`, which for a distant object means a round
  trip over the connection that just died. Two proxies that are the same object
  are equal without asking, and a proxy whose connection has gone is equal
  to nothing. The dead Runner's entry is found by identity and taken out, so
  nothing is raised and no stale "still running" entry is left behind in the
  menu.
* **Catches anything else that raises.** `connectionDied:` and the runner
  callbacks are wrapped, so an exception from some other corner cannot abort the
  Launcher.
* **Keeps the Launcher resident.** A Launcher is otherwise spawned on demand and
  quits when the last workflow finishes. That matters because injection races a
  Launcher spawned mid-burst — and because several Runners starting at once with
  no Launcher running will spawn *several* Launchers, which then wedge each
  other. A Launcher that is already running and already patched is the one every
  later Runner connects to.

Each method is swapped only after its signature is checked against the one the
replacement is written for, so an unexpected build is skipped rather than called
with arguments it cannot read.

The resident Launcher is a background app with no menu bar item or Dock icon
while it is idle.

### Configuration

All optional, read from this plugin's own preference domain:

| Key            | Type | Default | Meaning                                                        |
|----------------|------|---------|----------------------------------------------------------------|
| `KeepResident` | bool | `YES`   | Keep the Launcher running instead of letting it quit when idle. |
| `Verbose`      | bool | `NO`    | Log each deferred callback to the system log (view in Console). |

```
defaults write Wowfunhappy.WFHAutomator Verbose -bool YES
```

### Verifying

Three bursts of ten simultaneous workflows — thirty in all — completed with no
stuck `automator` or `Automator Runner` processes left behind, served by a single
Launcher that kept the same PID throughout. The same ten-at-a-time burst without
the plugin wedges the Launcher permanently within a round or two, and with no
Launcher running at all it spawns a pile of them that wedge each other.

Killing eight in-flight Runners at once, an abrupt mass connection death, leaves
the Launcher running with an empty menu and nothing in the log. Against a build
without the comparison fix the same test logs

```
caught NSInvalidReceivePortException out of -[AMLauncher connectionDied:]
```

and leaves six workflows listed in the menu bar as though they were still
running; without the exception guard on top of that, the Launcher aborts.

### The cold start

Everything above applies to a Launcher that is already running, which after the
first workflow of a login session it always is. The exception is that first
workflow: it starts a Launcher from cold, and SIMBL injection is a race against
it. Two workflows starting simultaneously from cold are fine, and so is anything
spaced more than a second or two apart. Three or more in the same instant can
wedge that first Launcher before the plugin is in it — and with no Launcher yet
running they each spawn one, so several appear and wedge each other.

Starting `Automator Launcher` at login closes that window, since the plugin is
then loaded before any workflow runs. This plugin does not install anything to do
that; add it as a login item if the window matters to you.
