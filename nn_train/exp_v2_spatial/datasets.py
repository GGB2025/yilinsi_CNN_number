"""Read-only reuse of already MD5-verified MNIST; no V1 writes or downloads."""
import numpy as np
from preprocess import ROOT,fit_canvas
DATA=ROOT.parent/'datasets'
def canonical(images): return np.stack([fit_canvas(a>=64) for a in images])
