# Ti60 digit CNN: measured training/export report

200/200 originals yielded exactly one cut at the fixed threshold. Pre-training stability audit rejected 5 originals. Retained: 135 train / 60 independent test. Real fraction in QAT batches: 25%.

Rejected: 0/19.jpg, 0/20.jpg, 1/11.jpg, 5/4.jpg, 5/12.jpg.

Source duplicates are grouped before the fixed per-class 14/6 split. Original files are unchanged. Rejected images never enter optimization or activation calibration.

| Model | MNIST test (10000) | Camera test (60) |
|---|---:|---:|
| fp32_pretrained | 98.08% | 78.33% |
| fp32_finetuned | 97.65% | 88.33% |
| integer | 97.70% | 88.33% |

The FP32 fine-tuned row uses the same trained fused weights before rounding; the pretrained row is stage A. MNIST test is re-cropped and normalized by the same integer OR 20-in-28 convention, not the untouched standard raster.

Training parameters (with BN): **3778**; folded inference parameters: **3738**. Weights+biases: **3888 bytes**; M/shift constants: **328 bytes**. Peak adjacent activation buffers: **7840 bytes**. With one int32 MAC accumulator: **12060 bytes**; with a full conv1 int32 accumulator map: **37144 bytes** / 332800 bytes (325 KiB).

No raw camera frame buffer, CCL label map, adaptive binarization line buffers, BRAM bank/width padding or RTL scheduling included; this is inference storage budgeting, not place-and-route utilization.

Margin recommendation: **602 integer logit units**, calibrated only on the internal 5000-example MNIST split. MNIST calibration only; 60 camera images are evaluation only, not sufficient for a production guarantee.

At that threshold, camera test accepted 49/60, accepted accuracy 97.96%. This is an observed evaluation, not threshold tuning.

## Pure integer confusion matrices

Rows = true label, columns = prediction, order 0..9.

mnist

```text
           0     1     2     3     4     5     6     7     8     9
 0 |   969     2     3     0     0     1     2     1     1     1
 1 |     2  1122     6     2     0     0     2     1     0     0
 2 |     5     0  1011     4     1     0     0     3     5     3
 3 |     0     0     2   989     0    11     0     6     0     2
 4 |     0     0     2     0   958     0     3     2     1    16
 5 |     3     4     2     3     0   869     5     3     1     2
 6 |    10     3     2     0     3     3   936     0     1     0
 7 |     0     4     9     0     4     0     0  1007     1     3
 8 |     7     1     3     7     4     2     2     1   938     9
 9 |     6     4     0     6     8     3     0     5     6   971
```

real

```text
           0     1     2     3     4     5     6     7     8     9
 0 |     6     0     0     0     0     0     0     0     0     0
 1 |     0     6     0     0     0     0     0     0     0     0
 2 |     0     0     6     0     0     0     0     0     0     0
 3 |     0     0     0     6     0     0     0     0     0     0
 4 |     0     0     0     0     5     1     0     0     0     0
 5 |     0     0     0     1     0     5     0     0     0     0
 6 |     0     0     0     0     0     1     4     0     1     0
 7 |     1     0     1     0     0     1     0     3     0     0
 8 |     0     0     0     0     0     0     0     0     6     0
 9 |     0     0     0     0     0     0     0     0     0     6
```

## Reproduction and hardware contract

Run from project root: `python nn_train/datasets.py`, `python nn_train/preprocess.py`, `python nn_train/quality_audit.py`, `python -u nn_train/train.py`, `python nn_train/export_validate.py`. See README.md for details.

Convolution uses signed int8 OIHW weights, uint8 NCHW inputs, zero point 0; int32 bias/acc/product; per-output-channel M/shift; arithmetic right shift without rounding; clip implements ReLU. Two max-pools follow conv1/conv2. GlobalSumPool sums 49 conv3 uint8 samples; `(sum*171197)>>23` is exact floor(sum/49) in its full legal range. FC uses one common weight scale and outputs comparable raw int32 logits; no ReLU/clip/requant on FC. The reciprocal 1/49 resides in the pool M. Lowest class index wins ties.

The deterministic camera preprocessing spec includes native frame resolution, replicated 63x63 box mean, C=12, 3x3 close then dilate, 8-connected area/span/border filters, nearby-fragment merge, and integer OR resizing. Foreground scale is 255, background 0. Raw stored orientation is preserved; source photos contain quarter-turns. These variants are learned from real training images; augmentation rotation remains within +/-15 degrees.

EMNIST: unavailable; MNIST only: <HTTPError 403: 'Forbidden'>

Sources: [MNIST download implementation/mirror](https://github.com/pytorch/vision/blob/main/torchvision/datasets/mnist.py), [NIST EMNIST](https://www.nist.gov/itl/products-and-services/emnist-dataset).

## Checks

- numpy_vs_independent_torch_all_intermediates: bit-exact on 20 held-out camera inputs
- pool_all_12496_sums: exact floor(sum/49)
- mem_roundtrip: all tensors exact
- originals_and_protected_files: all SHA-256 unchanged
- int32_overflow: all MAC and multiply bounds proven for any legal uint8 input
- split: duplicates grouped; exact original 14/6 per class; five training-side exclusions; no real test optimizer/calibration/threshold use

Preview: `nn_train/preview_real_28x28.png` (red border/DROP = excluded; yellow TE = held-out). Hardware weights: `rtl/nn/weights/`. Golden tensors and source hashes: `rtl/nn/sim_golden/`.
