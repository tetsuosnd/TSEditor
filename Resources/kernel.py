"""A private Julia kernel per notebook, using the Jupyter messaging protocol."""
import json, os, sys, queue, signal, subprocess, re
from jupyter_client import KernelManager
from jupyter_client.kernelspec import KernelSpecManager


def emit(**event):
    print(json.dumps(event, ensure_ascii=True, default=str), flush=True)


def execute(client, code):
    mid = client.execute(code, allow_stdin=False)
    count, outputs, displays, clear = None, [], {}, False
    while True:
        msg = client.get_iopub_msg(timeout=600)
        if msg["parent_header"].get("msg_id") != mid:
            continue
        kind, c = msg["msg_type"], msg["content"]
        if kind == "status" and c["execution_state"] == "idle":
            break
        if kind == "execute_input":
            count = c["execution_count"]
        if kind == "clear_output":
            clear = c.get("wait", False)
            if not clear:
                outputs.clear()
                displays.clear()
        if kind not in ("stream","error","execute_result","display_data","update_display_data"):
            continue
        if clear:
            outputs.clear()
            displays.clear()
            clear = False
        if kind == "stream":
            outputs.append(dict(output_type=kind, name=c["name"], text=c["text"]))
        elif kind == "error":
            outputs.append(dict(output_type=kind, ename=c["ename"], evalue=c["evalue"], traceback=c["traceback"]))
        else:
            display_id = c.get("transient", {}).get("display_id")
            item = dict(output_type="display_data", data=c["data"], metadata=c.get("metadata", {}))
            if kind == "update_display_data":
                for index in displays.get(display_id, []):
                    outputs[index] = item
                continue
            if kind == "execute_result":
                count = c["execution_count"]
                item.update(output_type=kind, execution_count=count)
            if display_id:
                displays.setdefault(display_id, []).append(len(outputs))
            outputs.append(item)
    while True:
        reply = client.get_shell_msg(timeout=30)
        if reply["parent_header"].get("msg_id") == mid:
            break
    result = reply["content"]
    failed = result.get("status") != "ok" or any(o["output_type"]=="error" for o in outputs)
    emit(outputs=outputs, count=result.get("execution_count", count), failed=failed)


# Keep notebook state in Main without opening a listening socket.
LOCAL_RUNNER = r"""
module NotebookRunner
using Base64
function formatResult(value, code)
    if isnothing(value) || endswith(rstrip(code), ";")
        return ("none", "")
    elseif showable(MIME"image/png"(), value)
        return ("png", base64encode(repr(MIME"image/png"(), value)))
    end
    return ("text", base64encode(repr(MIME"text/plain"(), value; context=:limit=>true)))
end

function run()
    println("ready")
    flush(stdout)
    for line in eachline(stdin)
        code = String(base64decode(line))
        mktemp() do _, io
            kind, result = redirect_stdio(stdin=devnull, stdout=io, stderr=io) do
                try
                    value = Base.include_string(Main, code, "cell.jl")
                    # A cell may load a package or define new display methods.
                    Base.invokelatest(formatResult, value, code)
                catch err
                    ("error", base64encode(sprint(showerror, err, catch_backtrace())))
                finally
                    flush(stdout)
                    flush(stderr)
                end
            end
            seekstart(io)
            println(kind, "|", base64encode(read(io)), "|", result)
            flush(stdout)
        end
    end
end
end
NotebookRunner.run()
"""


def local_session(executable):
    import base64
    proc = subprocess.Popen(
        [executable, "--startup-file=no", "--color=no", "-e", LOCAL_RUNNER],
        stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True
    )
    try:
        if proc.stdout.readline().strip() != "ready":
            raise RuntimeError("ローカル Julia を起動できませんでした。")
        emit(ready="Julia ローカル（通信制限）")
        for count, line in enumerate(sys.stdin, 1):
            code = json.loads(line)
            print(base64.b64encode(code.encode()).decode(), file=proc.stdin, flush=True)
            reply = proc.stdout.readline()
            if not reply:
                raise RuntimeError("ローカル Julia が終了しました。")
            kind, stream, data = reply.rstrip("\n").split("|")
            outputs = []
            if stream:
                outputs.append(dict(output_type="stream", name="stdout",
                                    text=base64.b64decode(stream).decode(errors="replace")))
            if kind in ("text", "error"):
                data = base64.b64decode(data).decode(errors="replace")
            if kind == "error":
                outputs.append(dict(output_type="error", ename="Julia", evalue=data,
                                    traceback=data.splitlines()))
            elif kind in ("text", "png"):
                mime = "image/png" if kind == "png" else "text/plain"
                outputs.append(dict(output_type="execute_result", execution_count=count,
                                    data={mime: data}, metadata={}))
            emit(outputs=outputs, count=count, failed=kind == "error")
    finally:
        proc.stdin.close()
        try:
            proc.wait(timeout=3)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait()


def main():
    specs = KernelSpecManager().get_all_specs()
    names = sorted(k for k,v in specs.items() if v["spec"].get("language","").lower()=="julia")
    if not names:
        raise RuntimeError("IJulia が未登録です。jupyter kernelspec list を確認してください。")
    wanted = sys.argv[1]
    if wanted and wanted not in names and wanted != "julia" and not wanted.startswith("julia-"):
        raise RuntimeError("Julia カーネルが見つかりません。")
    name = wanted if wanted in names else max(
        names, key=lambda n: tuple(int(x) for x in re.findall(r"\d+", n))
    )
    import socket
    with socket.socket() as probe:
        try:
            probe.bind(("127.0.0.1", 0))
        except PermissionError:
            executable = specs[name]["spec"]["argv"][0]
            if not os.path.isabs(executable) or os.path.basename(executable) != "julia":
                executable = "julia"
            return local_session(executable)
    km = KernelManager(kernel_name=name)
    try:
        km.start_kernel(cwd=os.getcwd(), stdin=subprocess.DEVNULL, stdout=sys.stderr, stderr=sys.stderr)
        client = km.client()
        client.start_channels()
        try:
            client.wait_for_ready(timeout=120)
            emit(ready=name)
            for line in sys.stdin:
                execute(client, json.loads(line))
        finally:
            client.stop_channels()
    finally:
        if km.has_kernel:
            km.shutdown_kernel(now=True)


if __name__ == "__main__":
    def stop(*_):
        raise SystemExit
    signal.signal(signal.SIGTERM, stop)
    try:
        main()
    except PermissionError as exc:
        emit(failure=f"カーネルの起動・通信に必要な権限を確認してください。{exc}")
    except queue.Empty:
        emit(failure="カーネルの応答がタイムアウトしました。")
    except Exception as exc:
        emit(failure=str(exc))
