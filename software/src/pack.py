"""Build-time only. Check the published ROMs and bind real Golden traces."""
import argparse, json, struct, hashlib
from pathlib import Path
import numpy as np

HERE=Path(__file__).resolve().parent
parser=argparse.ArgumentParser()
parser.add_argument("project",type=Path)
root=parser.parse_args().project.resolve()
nn=root/"rtl/nn"
v=root/"nn_train/exp_v2_spatial"
q=np.load(v/"quantized_model.npz")
x=np.load(v/"mnist_test_preprocessed.npz")
results=np.load(v/"mnist_integer_predictions.npz")
gold=nn/"sim_golden"
records=json.loads((gold/"index.json").read_text(encoding="utf8"))
rom=bytearray()
info={}
for layer in ("conv1","conv2","conv3","fc"):
    for kind in (("w","b") if layer=="fc" else ("w","b","M","shift")):
        key=layer+"_"+kind
        f=nn/"weights"/(key+".mem")
        info[f.name]=hashlib.sha256(f.read_bytes()).hexdigest()
        a=np.array([int(s,16) for s in f.read_text().split()],dtype="u1" if kind=="w" else "<u4")
        assert a.tobytes()==q[key].tobytes()
        rom.extend(a.tobytes())
assert len(rom)==10804
for c in range(10):
    i=int(np.flatnonzero((x["labels"]==c)&(results["logits"].argmax(1)==c)&(results["margins"]>=18000))[0])
    rom.extend(x["images"][i].tobytes())
    info["mnist_"+str(c)]=i
order=["conv1_acc","conv1","pool1","conv2_acc","conv2","pool2","conv3_acc","conv3","pool3","flatten","fc"]
traces=bytearray()
for row in sorted(records,key=lambda item:item["label"]):
    d=gold/row["directory"]
    assert len(rom)==10804+784*(10+len(traces)//(34546*4+8))
    rom.extend(bytes(int(w,16) for w in (d/"input.mem").read_text().split()))
    for name in order:
        f=d/(name+".txt")
        assert hashlib.sha256(f.read_bytes()).hexdigest()==row["files"][name]["sha256"]
        traces.extend(np.loadtxt(f,dtype="<i4").tobytes())
    traces.extend(struct.pack("<ii",row["prediction"],row["margin"]))
assert len(traces)==690920*4+20*8 and len(rom)==10804+784*30
(HERE/"model.bin").write_bytes(rom)
(HERE/"golden.bin").write_bytes(traces)
(HERE/"model.json").write_text(json.dumps(info,indent=2),encoding="utf8")
print("14 ROMs matched V2; 30 example inputs; 20 reference traces")
