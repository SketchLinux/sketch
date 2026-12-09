pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

// Work/break cycle. All durations are in seconds.
Singleton {
    id: root

    property int workDuration: 20 * 60
    property int warningLead: 15
    property int snoozeDuration: 5 * 60
    // No input for this long counts as a rest and restarts the work period.
    property int idleReset: 5 * 60
    // Every n-th break ends with time to stand up and move.
    property int longBreakEvery: 3
    property int gazeDuration: 38
    property int blinkDuration: 12
    property int farDuration: 20
    property int moveDuration: 3 * 60

    // Sound file played when a break ends; empty disables it.
    readonly property string chime: Quickshell.env("EYE_BREAK_CHIME") ?? ""

    property string state: "work" // "work", "break" or "paused"
    readonly property bool onBreak: state === "break"

    property double now: Date.now()
    // Not derived from `now`: that would re-evaluate on every tick and never expire.
    property double workEnd: Date.now() + workDuration * 1000
    readonly property int workRemaining: Math.max(0, Math.ceil((workEnd - now) / 1000))
    readonly property bool warning: state === "work" && !idle.isIdle && workRemaining <= warningLead

    property int completedBreaks: 0
    property var phases: []
    property int phaseIndex: 0
    readonly property var phase: onBreak ? phases[phaseIndex] : null
    property double phaseEnd: 0
    readonly property int phaseRemaining: Math.max(0, Math.ceil((phaseEnd - now) / 1000))

    // Name of the output that shows the exercises; the others are only dimmed.
    property string focusedOutput: ""

    function restartWork(seconds) {
        now = Date.now();
        workEnd = now + (seconds ?? workDuration) * 1000;
        state = "work";
    }

    function startBreak() {
        let list = [
            { kind: "gaze", duration: gazeDuration },
            { kind: "blink", duration: blinkDuration },
            { kind: "far", duration: farDuration }
        ];
        if ((completedBreaks + 1) % longBreakEvery === 0)
            list.push({ kind: "move", duration: moveDuration });
        phases = list;
        focusedOutput = "";
        focusedOutputQuery.running = true;
        state = "break";
        enterPhase(0);
    }

    function enterPhase(index) {
        phaseIndex = index;
        now = Date.now();
        phaseEnd = now + phases[index].duration * 1000;
        phaseTimer.restart();
    }

    function skip() {
        if (onBreak)
            restartWork();
    }

    function snooze() {
        if (onBreak)
            restartWork(snoozeDuration);
    }

    function togglePause() {
        if (state === "paused")
            restartWork();
        else
            state = "paused";
    }

    Timer {
        interval: 1000
        repeat: true
        running: root.state !== "paused"
        onTriggered: {
            let previous = root.now;
            root.now = Date.now();
            if (root.state !== "work" || idle.isIdle)
                return;
            // A long gap between ticks means the machine was suspended.
            if (root.now - previous > root.idleReset * 1000)
                root.restartWork();
            else if (root.now >= root.workEnd)
                root.startBreak();
        }
    }

    Timer {
        id: phaseTimer
        interval: root.phase ? root.phase.duration * 1000 : 0
        running: root.onBreak
        onTriggered: {
            if (root.phaseIndex + 1 < root.phases.length) {
                root.enterPhase(root.phaseIndex + 1);
                return;
            }
            root.completedBreaks++;
            if (root.chime !== "")
                chimePlayer.running = true;
            root.restartWork();
        }
    }

    IdleMonitor {
        id: idle
        enabled: root.state === "work"
        timeout: root.idleReset
        onIsIdleChanged: {
            if (!isIdle && root.state === "work")
                root.restartWork();
        }
    }

    Process {
        id: focusedOutputQuery
        command: ["niri", "msg", "--json", "focused-output"]
        stdout: StdioCollector {
            onStreamFinished: root.focusedOutput = JSON.parse(text).name
        }
    }

    Process {
        id: chimePlayer
        command: ["pw-play", root.chime]
    }

    IpcHandler {
        target: "break"

        function start(): void { root.startBreak(); }
        function skip(): void { root.skip(); }
        function snooze(): void { root.snooze(); }
        function pause(): void { root.togglePause(); }
        function status(): string {
            if (root.state === "work")
                return `work, break in ${root.workRemaining} s`;
            return root.state;
        }
    }
}
