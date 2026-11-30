pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Screen recording. Uses gpu-screen-recorder if installed, else wf-recorder. Files go to the Videos folder.
// Stop: qs -c tzeuk ipc call shot stop   (or `shot record` again)
Singleton {
    id: root

    property string tool: ""
    readonly property bool available: tool !== ""
    readonly property bool running: rec.running

    Process {
        running: true
        command: ["sh", "-c", "if command -v gpu-screen-recorder >/dev/null; then echo gpu-screen-recorder; elif command -v wf-recorder >/dev/null; then echo wf-recorder; fi; true"]
        stdout: StdioCollector { onStreamFinished: root.tool = text.trim() }
    }

    // g: "x,y WxH" in layout coordinates, or "" for the whole screen of Shot.scr
    function begin(g) {
        if (!available || rec.running) return
        const sn = Shot.scr ? Shot.scr.name : ""
        const m = /^(-?\d+),(-?\d+) (\d+)x(\d+)$/.exec(g || "")
        let cmd
        if (tool === "wf-recorder")
            cmd = m ? `wf-recorder -g "${g}" -f "$f"` : `wf-recorder -o "${sn}" -f "$f"`
        else
            cmd = m ? `gpu-screen-recorder -w region -region ${m[3]}x${m[4]}+${m[1]}+${m[2]} -f 60 -o "$f"`
                    : `gpu-screen-recorder -w "${sn}" -f 60 -o "$f"`
        rec.command = ["sh", "-c",
            'd="$(xdg-user-dir VIDEOS 2>/dev/null || echo "$HOME/Videos")"; mkdir -p "$d"; f="$d/rec-$(date +%F_%H-%M-%S).mp4"; '
            + 'notify-send -a tzeuk "Recording" "stop: qs -c tzeuk ipc call shot stop"; ' + cmd + '; notify-send -a tzeuk "Recording saved" "$f"']
        rec.running = true
    }
    function stop() {
        if (!rec.running) return
        Quickshell.execDetached(["pkill", "-SIGINT", "-f", "^" + tool])
    }

    Process { id: rec }
}
