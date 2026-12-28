import json, os, pathlib, signal, subprocess, sys, tempfile, time, urllib.request
from jupyter_client import BlockingKernelClient
from jupyter_client.kernelspec import KernelSpecManager

def emit(**data):
    print(json.dumps(data), flush=True)

def stop(*_):
    raise SystemExit

def serve(folder, proc):
    for _ in range(300):
        if proc.poll() is not None:
            raise RuntimeError("JupyterLab 起動失敗")
        files = list(pathlib.Path(folder).glob("jpserver-*.json"))
        if files:
            try:
                info = json.loads(files[0].read_text())
                break
            except ValueError:
                pass
        time.sleep(.1)
    else:
        raise TimeoutError("JupyterLab 起動タイムアウト")
    base = info["url"]
    token = info["token"]
    specs = KernelSpecManager().get_all_specs()
    kernel = next((k for k,v in specs.items() if v["spec"]["language"].lower()=="julia"), None)
    if not kernel:
        raise RuntimeError("Julia カーネルが未登録です。IJulia と jupyter kernelspec list を確認してください。")
    body = dict(path=sys.argv[1], name="TSEditor", type="console",kernel=dict(name=kernel))
    req = urllib.request.Request(base+"api/sessions",json.dumps(body).encode(),
          {"Authorization":"token "+token,"Content-Type":"application/json"})
    with urllib.request.urlopen(req,timeout=60) as res:
        kid = json.load(res)["kernel"]["id"]
    client = BlockingKernelClient(connection_file=os.path.join(folder,"kernel-"+kid+".json"))
    client.load_connection_file()
    client.start_channels()
    try:
        client.wait_for_ready(timeout=100)
        emit(url=base+"lab?token="+token, text="Julia • "+kid[:8]+"\n")
        for line in sys.stdin:
            code=json.loads(line)
            if not code:
                emit(url=base+"lab?token="+token)
                continue
            mid=client.execute(code,allow_stdin=False)
            while True:
                msg=client.get_iopub_msg(timeout=600)
                if msg["parent_header"].get("msg_id")!=mid:
                    continue
                kind,c=msg["msg_type"],msg["content"]
                if kind=="status" and c["execution_state"]=="idle":
                    emit(done=True)
                    break
                if kind=="stream":
                    emit(text=c["text"])
                elif kind=="error":
                    emit(text="\n".join(c["traceback"])+"\n")
                elif kind in ("execute_result","display_data"):
                    data=c["data"]
                    if "image/png" in data:
                        emit(image=data["image/png"])
                    else:
                        emit(text=data.get("text/plain","")+"\n")
    finally:
        client.stop_channels()

with tempfile.TemporaryDirectory() as folder:
    proc=subprocess.Popen([sys.executable,"-m","jupyterlab","--no-browser","--ServerApp.ip=127.0.0.1",
        "--ServerApp.root_dir="+os.getcwd(),"--ServerApp.port=8899"],env=dict(os.environ,JUPYTER_RUNTIME_DIR=folder),
        stdin=subprocess.DEVNULL,stdout=sys.stderr)
    signal.signal(signal.SIGTERM,stop)
    try:
        serve(folder,proc)
    except Exception as e:
        emit(text=repr(e),done=True)
    finally:
        proc.terminate()
        try:
            proc.wait(timeout=8)
        except subprocess.TimeoutExpired:
            proc.kill()
