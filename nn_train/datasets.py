"""Direct IDX downloader; no torchvision/home-directory caches."""
from pathlib import Path
import gzip, hashlib, json, struct, urllib.request, zipfile
import numpy as np
from preprocess import ROOT, fit_canvas

DATA=ROOT/'datasets'
MNIST={
 'train-images-idx3-ubyte.gz':'f68b3c2dcbeaaa9fbdd348bbdeb94873',
 'train-labels-idx1-ubyte.gz':'d53e105ee54ea40749a09fcbcd1e9432',
 't10k-images-idx3-ubyte.gz':'9fb629c4189551a2d022fa330f9573f3',
 't10k-labels-idx1-ubyte.gz':'ec29112dd5afa0611ce80d1b7f02629c'}

def download(url,path,timeout=30,md5=None):
    path.parent.mkdir(parents=True,exist_ok=True)
    if path.exists() and (md5 is None or hashlib.md5(path.read_bytes()).hexdigest()==md5): return
    partial=path.with_suffix(path.suffix+'.partial')
    print('download',url,flush=True)
    try:
        with urllib.request.urlopen(url,timeout=timeout) as r, partial.open('wb') as f:
            while chunk:=r.read(1024*1024): f.write(chunk)
        if md5 and hashlib.md5(partial.read_bytes()).hexdigest()!=md5: raise ValueError('MD5 mismatch '+str(path))
        partial.replace(path)
    except Exception:
        partial.unlink(missing_ok=True); raise

def idx(path):
    with gzip.open(path,'rb') as f: raw=f.read()
    dims=raw[3]; shape=struct.unpack('>'+'I'*dims,raw[4:4+4*dims])
    return np.frombuffer(raw,offset=4+4*dims,dtype=np.uint8).reshape(shape).copy()

def prepare(mnist_only=False):
    DATA.mkdir(parents=True,exist_ok=True); status={}
    for name,md5 in MNIST.items():
        p=DATA/'mnist'/name
        for base in ['https://ossci-datasets.s3.amazonaws.com/mnist/','https://storage.googleapis.com/cvdf-datasets/mnist/']:
            try: download(base+name,p,md5=md5); break
            except Exception as e: print(type(e).__name__,str(e),flush=True)
        else: raise RuntimeError('MNIST unavailable')
    status['mnist']='downloaded and MD5 verified; 60000 training / 10000 test'
    np.savez_compressed(DATA/'mnist.npz',train_x=idx(DATA/'mnist/train-images-idx3-ubyte.gz'),train_y=idx(DATA/'mnist/train-labels-idx1-ubyte.gz'),test_x=idx(DATA/'mnist/t10k-images-idx3-ubyte.gz'),test_y=idx(DATA/'mnist/t10k-labels-idx1-ubyte.gz'))
    if mnist_only:
        status['emnist']='skipped for V2 reproduction'
        (DATA/'download_status.json').write_text(json.dumps(status,indent=2),encoding='utf-8')
        return
    # NIST archive is attempted explicitly; all bytes, including partials, stay in DATA.
    try:
        archive=DATA/'emnist/gzip.zip'
        download('https://biometrics.nist.gov/cs_links/EMNIST/gzip.zip',archive,timeout=20)
        with zipfile.ZipFile(archive) as z:
            for name in z.namelist():
                if 'emnist-digits-' in name and name.endswith('.gz'):
                    target=DATA/'emnist'/Path(name).name
                    target.write_bytes(z.read(name))
        np.savez_compressed(DATA/'emnist_digits.npz',
            train_x=idx(DATA/'emnist/emnist-digits-train-images-idx3-ubyte.gz').transpose(0,2,1),
            train_y=idx(DATA/'emnist/emnist-digits-train-labels-idx1-ubyte.gz'),
            test_x=idx(DATA/'emnist/emnist-digits-test-images-idx3-ubyte.gz').transpose(0,2,1),
            test_y=idx(DATA/'emnist/emnist-digits-test-labels-idx1-ubyte.gz'))
        status['emnist']='downloaded; transpose(0,2,1) fixes IDX orientation; digits split only'
    except Exception as e: status['emnist']='unavailable; MNIST only: '+repr(e)
    (DATA/'download_status.json').write_text(json.dumps(status,indent=2),encoding='utf-8')
    print(status,flush=True)

def canonical(images):
    return np.stack([fit_canvas(a>=64) for a in images])

if __name__=='__main__':
    import argparse
    parser=argparse.ArgumentParser()
    parser.add_argument('--mnist-only', action='store_true')
    prepare(parser.parse_args().mnist_only)
