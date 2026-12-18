# macOS port report

**Role of this document: it answers one question. Does this package produce the
same results as the upstream repository?** It records what was kept and dropped,
what was changed, and the measurements that back the answer. Read it if you are
auditing, citing, or redistributing this package. If you only want to run an
analysis, read `SOP.md` instead.

Answer: yes. One line of the authors' code is modified, the modification cannot
change any value, and the authors' example reproduces byte-identically on
Apple Silicon CPU. Evidence in section 5.

| | |
|---|---|
| Upstream | https://github.com/maovshao/VHSeek |
| Upstream paper | Liu et al., Nat Commun (2026), https://doi.org/10.1038/s41467-026-79392-x |
| Verified on | macOS Apple Silicon, miniconda, Python 3.12, torch 2.15.0, no CUDA |
| Authors' environment | Ubuntu 22.04, PyTorch 2.12.0+cu130, CUDA 13.0, H100 80GB x8 |
| Verified | 2026-12-09 |

---

## 1. Summary of differences

| Item | Upstream | This package | Kind | Effect on results |
|---|---|---|---|---|
| package versions | unpinned | `datasets==4.0.0`, `pyarrow==17.0.0` | environment | none |
| DataLoader workers | `num_workers=4` | `num_workers=0` | 1 line of code | none |
| DNA batch size | `-bs 128` | `-bs 1`, adjustable with `-b` | CLI argument | none |
| compute device | CUDA | CPU | hardware | none |
| invocation | notebook cells, manual | `bash run.sh` | added | none |
| branches per run | one model per manual call | every applicable model, one output pair each | added | none |
| input validation | none | automatic, step 1 | added | none |
| embedding merge | no CLI entry point | called by `run.sh` step 4 | added | none |
| result report | none | `REPORT.md` | added | none |
| install check | none | `setup.sh` | added | none |

The only modified author file:

```
system/vhseek/esm_embedding_generate.py:56
-  num_workers=4
+  num_workers=0
```

Revert with `git apply -R docs/01_esm_num_workers.patch`.

---

## 2. What was kept, and what was dropped

The authors' repository is about 57 MB of working tree. This package ships 46 MB
of it: everything host prediction reads, and nothing else.

### Kept

| Path | Size | Why |
|---|---|---|
| `system/vhseek/` (8 files) | 68K | the import closure of the three entry points |
| `system/example/model/vhseek` | 18M | combined-branch weights |
| `system/example/model/vhseek_aido_300` | 13M | DNA-only weights |
| `system/example/model/vhseek_esm2_650` | 14M | protein-only weights |
| `system/example/data/util/index` | 168K | host label index, 7,463 labels |
| `system/example/data/util/taxonomy` | 732K | host taxonomy for rank transfer |
| `reference/sequence/` | 220K | the authors' three example viruses |
| `reference/expected/` | 24K | the six result files they published for them |
| `system/requirements.sh` | 4K | the authors' install script, kept unchanged for reference |
| `system/lib/` | 40K | install, input check, comparison, summary |
| `run.sh`, `setup.sh`, `validate.sh` | 20K | pipeline, install check, reproducibility check |
| `LICENSE`, `system/LICENSE` | 8K | the upstream MIT notice, verbatim |
| `docs/` | 196K | documentation and the macOS patch |

The eight files under `system/vhseek/` are the import closure of the three entry
points, determined by AST traversal: six modules plus the two `__init__.py`
files that make them importable. Nothing else reaches the inference path.

`reference/` is what `validate.sh` runs and compares against, so it ships inside
the package rather than being fetched.

### Dropped from the upstream repository

| Path | Size | Reason |
|---|---|---|
| `main.ipynb` | 7.8M | paper analysis notebook |
| `pipeline.ipynb` | 1.6M | example notebook; `run.sh` performs the same steps |
| `vhseek/vhseek_train.py` | 12K | training only |
| `vhseek/vhseek_util/statistics_util.py` | 192K | figure generation; reads `vhseek_data/` paths |
| `example/data/embedding/` | 1.4M | the authors' precomputed example embeddings |
| `example/figure/VHSeek.png` | 548K | paper figure |
| upstream `README.md`, `example/README.md`, `.gitignore` | 12K | upstream documentation, replaced by `docs/` here |

`statistics_util.py` and `vhseek_train.py` are imported by no module on the
inference path, so dropping them cannot affect predictions.

Dropping `example/data/embedding/` deserves a note. VHSeek is a trained
classifier, not a BLAST-style search against reference sequences. The training
knowledge lives in the weights under `system/example/model/`; the embeddings the
authors ship are the inputs to their own example, and prediction never opens
them.

### Not part of the repository at all

The Zenodo data release (`vhseek_data.zip`, 6.3 GB, 7.4 GB extracted) holds the
training and benchmark data behind the paper's figures. It is published
separately from the code, nothing in this package reads it, and it is not needed
to predict a host.

---

## 3. The three fixes

### Fix 1. Package version conflict (not macOS-specific)

```
ImportError: pyarrow requires NumPy 2.0 or newer, found 1.26.4
```

`modelgenerator` requires `numpy<2`, pinning numpy to 1.26.4. `requirements.sh`
has no version pins, so pip installs pyarrow 26, which is built against the
numpy 2 ABI. pyarrow's metadata does not declare that constraint, so pip's
resolver never sees the conflict. A conda environment does not help, because the
conflict is inside pip's own resolution.

Fixed by pinning `datasets==4.0.0` and `pyarrow==17.0.0` (`system/lib/fix_env.sh`,
called by `setup.sh`).

Note that `import modelgenerator` is not a sufficient check. The real import path
is `modelgenerator.tasks.Embed`, and that is where the conflict surfaces.


### Fix 2. DataLoader worker pickling (macOS-specific)

```
AttributeError: Can't get local object 'esm_embedding_generate.<locals>.collate'
```

`collate` is defined inside `esm_embedding_generate()`, so it is a local
function. macOS defaults to the `spawn` start method, which pickles the callable
to send it to worker processes, and a local function cannot be pickled. Linux
defaults to `fork`, so this never appears in the authors' environment.

Fixed by `num_workers=0`: the main process does the collation itself. The
computation is unchanged. Already applied in this package.


### Fix 3. DNA batch size (hardware adaptation, not a code change)

```
[I ...] Total chunks to embed: 73
model.safetensors: 100%|...| 1.20G/1.20G
zsh: killed     python vhseek/aido_embedding_generate.py ...
```

The model downloads, then the OS kills the process (OOM). `-bs` defaults to 128;
a batch of genomes chunked at 4,000 bp gave 73 chunks, and 73 < 128, so the code
tries one batch. Feeding 73 sequences of 4,000 tokens to AIDO.DNA 300M needs tens
of GB for attention activations alone. Reasonable on 8x H100, impossible on a
single CPU machine.

Fixed by CLI argument only. `run.sh` defaults to 1 and `-b` raises it. Measured
about 13 s per chunk on Apple Silicon CPU.

Results are unaffected because `chunk_sequence` splits at a fixed 4,000 bp
regardless of batch size, each chunk is mean-pooled on its own, and chunks are
then averaged per virus. There is no cross-sequence attention, so batch size is
a scheduling choice.


---

## 4. Other findings (no fix needed)

**No GPU.** VHSeek falls back to CPU when `torch.cuda.is_available()` is false.
All three entry points share this structure. MPS is not used.

**openfold build.** `requirements.sh` tries to build openfold, which fails on
macOS. It is not on the inference path, so the failure is harmless.

**No CLI for the merge step.** `merge_embedding` is a function with no
`argparse` entry point; the authors call it from a notebook cell. `run.sh` wraps
it in `python -c`.

**s3fs warning.** `datasets` emits a deprecation warning. Cosmetic.

### Rows that round to 0.000

Recorded here because the equivalence check has to account for it.

`get_topk_sparse` in `util.py` applies a `data != 0` filter right after top-K
selection, and that filter tests the value before rounding. A score such as
2.3e-07 passes it, is kept, and then prints as `0.000` under `{prob:.3f}`. Runs
of the current code therefore contain rows that read as `0.000`.

The `label_transfer` file published in `example/result/` does not contain such
rows, while the `probability` file in the same folder does. The comparison in
`validate.sh` accounts for this by counting rows that round to 0.000 separately
and not treating them as a difference. Every other extra or missing entry is
treated as a difference.

This is unrelated to the macOS changes. Section 5.1 gives the evidence.

### Undeclared dependency pins

Two packages must be held at specific versions. Neither constraint appears in
any package's metadata, so pip resolves past both and the failure only shows up
at import time, in an environment built from scratch.

| Pin | Symptom without it | Why the metadata misses it |
|---|---|---|
| `pyarrow==17.0.0` | `ImportError` on the AIDO path, numpy ABI mismatch | pyarrow 26 is built against the numpy 2 ABI but does not declare it, while `modelgenerator` requires `numpy<2` |
| `docstring-inheritance==2.2.2` | `ModuleNotFoundError: No module named 'docstring_inheritance.docstring_inheritors'` | later releases moved that submodule; `modelgenerator/utils/kwargs_doc.py` imports it and does not pin it |

`install.sh` also pins `torch==2.15.0`, which is a different kind of pin.
Nothing is known to break without it; it is there so that an install done later
reproduces the figures in `VALIDATION.md`. It falls back to the current release
when that version is unavailable for the machine, and says so.

Both are applied by `system/lib/install.sh`. The second must come after
`modelgenerator` and needs `--force-reinstall`, because pip pulls a newer
version in while resolving it. The authors apply the same pin in the last line
of their `requirements.sh`.

An environment that already has these versions gives no sign that the pins
matter, which is why the install path was verified in an empty environment
rather than in a working one.

### Input data requirements

Duplicate protein IDs overwrite each other silently in `embedding_dic[label]`,
so proteins disappear without warning. A virus present in only one FASTA aborts
`merge_embedding`, which requires exact key equality. `run.sh` checks both in
step 1; fix IDs with `python system/lib/fix_protein_ids.py`.

---

## 5. Verification record

### 5.1 Authors' example, reproduced

Output of the install check followed by a run on the authors' example data,
2026-12-09. `setup.sh` alone runs no analysis; the embedding and prediction rows
below come from the run that followed it.

| Step | Result |
|---|---|
| environment | torch, modelgenerator, esm, numpy/pyarrow all pass |
| files | every package file then checked was present, macOS patch confirmed applied (the list has since grown to the 19 files `setup.sh` checks today) |
| DNA embedding | 42 chunks, 3 viruses aggregated, 535.8 s |
| protein embedding | 235 in / 235 collected, 3 viruses aggregated, 199.9 s |
| merge | 3 viruses, 2,304 dimensions |
| prediction | CPU, 7,463 labels, files written |

235 proteins in and 235 collected means no silent loss from duplicate IDs.

Against the authors' published result:

| File | Result |
|---|---|
| `vhseek_probability` | **md5 identical** (`b5713c148b0e53978817404268685482`) |
| `vhseek_label_transfer` | **exact match** once 0.000 rows are excluded |

The raw model output is byte-identical, so the computation matches upstream.

The four-row difference: the authors' file has 45 lines, the reproduction 49, and
all four added rows belong to Norovirus and score 0.000. Those entries are
present in the authors' own `vhseek_probability` in the same folder, so a
`label_transfer` derived from it must contain them. Mechanism in section 4.

Earlier, embeddings regenerated from the authors' example sequences on Apple
Silicon CPU matched their H100 values to within 1.9e-06 maximum absolute error,
minimum cosine similarity 0.99999994, at the float32 precision limit. Values
also agreed between the user's conda environment and a separate Linux
environment.

### 5.2 Byte-identity of copied files

Re-checked 2026-12-18 against a fresh `git clone` of
`https://github.com/maovshao/VHSeek`, file by file with `cmp`.

| Item | Result |
|---|---|
| 3 model weight files | identical |
| `system/example/data/util/index`, `taxonomy` | identical |
| the authors' 2 example sequence files, in `reference/sequence/` | identical |
| the authors' 6 published result files, in `reference/expected/` | identical |
| `requirements.sh`, `LICENSE` | identical |
| `system/vhseek/`, 8 files | 7 identical; `esm_embedding_generate.py` differs by one line |
| that one line | `num_workers=4` to `num_workers=0`, line 56, and nothing else |

The file shipped here is already patched, so nothing has to be applied by hand.
`docs/01_esm_num_workers.patch` records the change and lets anyone reverse it.

The md5 of the authors' published `vhseek_probability`, quoted in 5.1, was
confirmed against both the upstream copy and the copy in `reference/expected/`:
`b5713c148b0e53978817404268685482`.

### 5.3 Independent checks of the pipeline's internals

Two steps sit between the authors' code and the result, so both were verified
independently rather than taken on trust. Each check is a property of the code
and can be repeated on the output of any run, including `validate.sh`.

**Embedding integrity.** Across a multi-virus run, the three embedding files held
the expected dimensions with no NaN or Inf, and their key sets agreed.

| File | Dimensions | NaN/Inf |
|---|---|---|
| `virus_aido_300.pkl` | 1024 | none |
| `virus_esm2_650.pkl` | 1280 | none |
| `virus.pkl` | 2304 | none |

**Merge order.** `util.py:merge_embedding` is `torch.cat([protein, dna])`, so the
order is protein 1,280 then nucleotide 1,024. Concatenating in that order by hand
and comparing against `virus.pkl` gives **maximum absolute error 0.000e+00** for
every virus. The weights were trained in that order, so reversing it destroys the
result. This is the step most easily got wrong when repackaging, which is why it
was checked rather than assumed.

**Rank transfer.** `build_prediction_taxonomy` was reimplemented from scratch
using only `probability` and the authors' taxonomy file, treating the `_`
placeholder as None exactly as the authors' loader does. Recomputed 315 lines,
pipeline 315 lines, byte-identical.

These verify that the pipeline behaves as designed. Whether a prediction is
biologically correct is a separate question and is not addressed here.

### 5.4 Not covered

- Biological accuracy of the predictions. Depends on VHDB coverage.
- Input beyond the formats `check_input.py` recognises.
- GPU environments. Verified on CPU only.

### 5.5 Re-verifying

The authors' example data and their published result ship with this package, in
`reference/`, so the comparison in 5.1 is not one-off: `bash validate.sh` repeats
it at any time and compares all six output files. The byte-identity table in 5.2
needs an upstream clone, since that is what it compares against.

What can be checked at any time, on your own data, is run-to-run
reproducibility:

```bash
bash run.sh -o output/run1
bash run.sh -o output/run2
shasum output/run1/result/* output/run2/result/*
```
