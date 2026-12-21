"""Independent, build-time NumPy oracle for the staged executable's --test output."""
from pathlib import Path
import csv
import numpy as np

root=Path(__file__).resolve().parent
rows=list(csv.DictReader((root/'comparison.csv').open(encoding='utf-8-sig')))
assert len(rows)==30
with (root/'manual_test.bin').open('rb') as stream:
    prototypes=np.fromfile(stream,'u1',7840).reshape(10,28,28)
    kernels=np.fromfile(stream,'<i4',72).reshape(8,3,3)
    record=np.dtype([('image','u1',(28,28)),('maps','<i4',(8,28,28)),('means','<f8',(72,)),('scores','<i4',(10,))])
    data=np.fromfile(stream,record,30)
    assert not stream.read()
expected=np.array([[[-1,-2,-1],[0,0,0],[1,2,1]],[[-1,0,1],[-2,0,2],[-1,0,1]],
                   [[-2,-1,0],[-1,0,1],[0,1,2]],[[0,-1,-2],[1,0,-1],[2,1,0]]])
np.testing.assert_array_equal(kernels[::2],expected)
np.testing.assert_array_equal(kernels[1::2],-expected)
old=np.fromfile(root/'before_compare/trace30.bin',dtype=np.dtype([('layers','<i4',(34546,)),('image','<i4',(28,28)),('info','<i4',(4,)),('accepted','?')]))
order=list(range(10))+list(range(10,30,2))+list(range(11,30,2))
np.testing.assert_array_equal(data['image'],old['image'][order])
assert not any(np.array_equal(a,b) for a in prototypes for b in data['image'])
all_images=np.concatenate([prototypes,data['image']])
patches=np.lib.stride_tricks.sliding_window_view(np.pad(all_images,((0,0),(1,1),(1,1))),(3,3),axis=(1,2))
maps=np.maximum(0,np.einsum('nxyij,cij->ncxy',patches,kernels))
np.testing.assert_array_equal(maps[10:],data['maps'])
means=np.stack([col.mean(axis=(2,3)) for row in np.split(maps,[9,19],axis=2)
                for col in np.split(row,[9,19],axis=3)],axis=-1).reshape(40,72)
np.testing.assert_array_equal(means[10:],data['means'])
norm=means/np.linalg.norm(means,axis=1,keepdims=True)
scores=np.floor(10000*(norm[10:]@norm[:10].T)+.5).astype(int)
np.testing.assert_array_equal(scores,data['scores'])
for i,r in enumerate(rows):
    a,b=np.argsort(-scores[i],kind='stable')[:2]
    assert [int(r[k]) for k in ['manual','second','similarity','secondScore','gap']]==[a,b,scores[i,a],scores[i,b],scores[i,a]-scores[i,b]]
    assert int(r['truth'])==i%10
    prev=old[order[i]]
    assert (int(r['cnn']),int(r['margin']),int(r['confidence']),r['accepted']=='True')==(prev['info'][0],prev['info'][2],prev['info'][3],prev['accepted'])
print("PASS independent oracle: 188160 responses, 2160 means, 300 similarity scores, 30 rankings + gaps")
for j in range(3):
    group=rows[10*j:10*j+10]
    print(group[0]['group'],*[sum(r[k]==r['truth'] for r in group) for k in ['cnn','manual']])
