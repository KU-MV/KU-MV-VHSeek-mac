# Validation

**Role of this document: the evidence that this macOS port produces the
authors' results.** What was changed to get there is in `MACOS_PORT.md`; how to
read a prediction is in `SOP.md`.

Two separate questions are answered here, and they need different evidence.

| Question | Evidence | When |
|---|---|---|
| Does this port compute what upstream computes? | byte comparison against the authors' published result | once, recorded in section 1 |
| Does this installation reproduce a known result? | `bash validate.sh` against a frozen reference | any time, on any machine |

---

## 1. Agreement with upstream

Run on the authors' own example data, 2026-12-09, in the `vhseek` conda
environment on macOS Apple Silicon, CPU only.

| File | Result |
|---|---|
| `vhseek_probability` | md5 identical to the authors' published file, `b5713c148b0e53978817404268685482` |
| `vhseek_label_transfer` | exact match once four `0.000` rows are excluded |

The raw model output is byte-identical, so the computation matches upstream.

### The four-row difference

Not a macOS effect. The published `label_transfer` has 45 lines; the
reproduction has 49. All four added rows score `0.000`.

Cause: `get_topk_sparse` in `vhseek_util/util.py` filters on `data != 0` using
the value before rounding, so a score such as 2.3e-07 survives the filter and
then prints as `0.000`. Runs of the current code therefore contain such rows.
The comparison counts them separately rather than treating them as differences.
`MACOS_PORT.md` section 4 has the mechanism.

### Embedding precision

Embeddings regenerated from the authors' example sequences on Apple Silicon CPU
matched the authors' H100 values to within **1.9e-06 maximum absolute error**,
minimum cosine similarity **0.99999994**. That is the float32 precision limit.
Values also agreed between the user's conda environment and a separate Linux
environment.

This is the reason section 2 compares with a tolerance rather than by checksum.

### Files copied from upstream

md5 comparison of everything taken from the upstream repository, re-verified
after relocating the package out of the upstream clone: 10 of 10 checksums
matched.

| Item | Result |
|---|---|
| 3 model weight files | identical |
| `system/example/data/util/` entire tree, recursive | identical |
| `requirements.sh`, `LICENSE` | identical |
| 7 inference modules | identical except the one patched line |

---

## 2. Reproducing the authors' result on your own machine

```bash
conda activate vhseek
bash validate.sh
```

About 15 minutes. The script embeds the authors' three example viruses from
scratch, predicts with all three models, and compares all six output files
against the result files the authors published with the paper.

### Why this reference

The comparison target is not a value measured on the maintainer's machine. It
is the authors' own published output, shipped in `reference/expected/`. A pass
therefore says something stronger than "this install is self-consistent": it
says this install reproduces the result the authors report.

`reference/sequence/` holds the authors' example input: *Escherichia* phage
HeinrichReichert, a human norovirus, and Lake Victoria marburgvirus DRC1999.
Three viruses, 235 proteins, spanning a bacterial host, a human host and a bat
reservoir. Both directories are taken unchanged from the upstream repository and
are covered by its MIT license, like the model weights in `system/`.

No sequence data of the user's is involved, and none ships with this package.

### Result of the reference run

Run on macOS Apple Silicon, CPU only, 2026-12-16. Wall clock 13 min 17 s:
nucleotide embedding 584.8 s over 42 chunks, protein embedding 204.9 s with 235
proteins in and 235 collected, prediction and comparison under 5 s.

| File | Viruses | Largest score shift | Verdict |
|---|---|---|---|
| `vhseek_probability` | 3 | 0.0000 | PASS |
| `vhseek_label_transfer` | 3 | 0.0000 | PASS, 4 rows rounding to 0.000 |
| `vhseek_aido_300_probability` | 3 | 0.0000 | PASS |
| `vhseek_aido_300_label_transfer` | 3 | 0.0000 | PASS, 4 rows rounding to 0.000 |
| `vhseek_esm2_650_probability` | 3 | 0.0000 | PASS |
| `vhseek_esm2_650_label_transfer` | 3 | 0.0000 | PASS |

The largest score shift was 0.0000 on every file, so agreement is exact at the
printed precision rather than merely inside the tolerance. The rows that round
to 0.000 appear in the two branches described above and nowhere else.

### Repeated in an environment built from scratch

The run above used an environment that had been in use for some time. To check
that the result does not depend on that history, an empty conda environment was
created and the documented install path was followed end to end.

| Step | Result |
|---|---|
| `conda create -n vhseek_clean python=3.12` | python 3.12.16, osx-arm64 |
| `bash system/lib/install.sh` | 7 of 7 imports available |
| `bash setup.sh` | every check passed (the list has since grown; `setup.sh` checks 19 package files today) |
| `bash validate.sh` | 6 of 6 files PASS, largest score shift 0.0000 |

Wall clock for the run: 12 min 34 s, with nucleotide embedding 544.4 s and
protein embedding 204.3 s. Every score matched the values from the established
environment exactly, so the result depends on the pinned versions and not on
anything accumulated in a particular environment.

The first attempt at this failed, and the failure is the reason the check was
worth running. `modelgenerator` imports a submodule of `docstring-inheritance`
that later releases moved, and nothing declares the constraint. An environment
that already had the right version gave no sign of the problem. See
`MACOS_PORT.md`, Undeclared dependency pins.

### Agreement with the values printed in the paper

The same run reproduces figures the authors published, to three decimals.

| Value | This run | Paper |
|---|---|---|
| *Escherichia coli* K-12, phage HeinrichReichert | 0.698 | Fig. 1c |
| *Escherichia coli* | 0.963 | Fig. 1c |
| *Escherichia* | 0.995 | Fig. 1c |
| Enterobacteriaceae | 1.000 | Fig. 1c |
| *Rousettus aegyptiacus*, Lake Victoria marburgvirus DRC1999 | 0.984 | Fig. 4c and the Results text |

### What counts as a pass

Not byte-identity. Embeddings are float32 and differ in the last bits between
machines, as section 1 shows, so the test is:

1. every virus keeps the **same top-ranked host at every taxonomic rank**, and
2. no score moves by more than **0.01**

`system/lib/compare_result.py` performs the comparison and reports the largest
score shift it saw even when the run passes. A shift of a few thousandths is
normal between machines. A changed top host at any rank is not, and fails.

### The one tolerated difference

The authors' published files omit entries whose score rounds to `0.000`, for the
reason given in section 1. The current code produces them. Those extra rows are
counted and reported, not failed. Any other extra or missing entry fails.

## 3. The versions this was validated against

`install.sh` pins three packages and leaves the rest to pip, so a machine set up
later may not get the same set. These are the versions the runs above used, as
`install.sh` reports them at the end of an install:

| Package | Version | Pinned by `install.sh` |
|---|---|---|
| python | 3.12 | by the `conda create` line |
| torch | 2.15.0 | yes, with a fallback |
| numpy | 1.26.4 | yes, `numpy<2` |
| pyarrow | 17.0.0 | yes |
| datasets | 4.0.0 | yes |
| docstring-inheritance | 2.2.2 | yes |

torch is pinned so that an install done months from now reproduces the numbers
above rather than whatever pip resolves that day. The pin is not a hard
requirement: nothing is known to break on a newer torch, and if `torch==2.15.0`
is unavailable for a machine (a future Python, say) `install.sh` says so and
installs the current release instead. An Intel Mac is a different case: no
recent torch is published for it at all, so `install.sh` stops with that
message rather than appearing to work.

Either way the check that decides is empirical. `validate.sh` compares a fresh
run against the authors' published numbers, so run it after any install and
treat a failure there as the signal that something in the environment moved.
Record the versions above with any result you publish.

### The pinned installer, re-run from an empty environment

`install.sh` changed after the runs above: torch is now pinned and the chip is
checked before anything installs. Re-run on 2026-12-18 in a fresh
`conda create -n vhseek_test python=3.12`, on the same Apple Silicon machine:

| Step | Result |
|---|---|
| chip check | passed without comment on `arm64` |
| step 1 | `torch 2.15.0 (the validated version)` |
| steps 2 to 5 | no failures |
| step 6 | 7 of 7 imports available |
| reported versions | numpy 1.26.4, pyarrow 17.0.0, datasets 4.0.0, docstring-inheritance 2.2.2, torch 2.15.0 |
| `bash setup.sh` after it | 23 checks pass: torch, the two import paths, 19 package files, the macOS patch |

The version set is identical to the table above, which is what the pin is for.
`setup.sh` pinned the environment again in that fresh install and wrote its
snapshot as `.setup/env_before.vhseek_test.txt`, one file per environment, so a
second environment does not overwrite the first one's restore point.

## 4. What validation does not cover

Both sections above test that the software computes what it should. Neither
tests whether a prediction is biologically correct.

- Agreement with upstream says the arithmetic matches, not that the answer is
  right.
- A passing `validate.sh` says this machine reproduces the reference, not that
  the reference is correct.
- Accuracy on viruses whose lineage is thinly covered in VHDB is not measured
  here and is not measurable from this package. `CONCEPT.md` section 6 explains
  why the training data sets that limit.

For the authors' own accuracy figures, see the paper cited in `../README.md`.
