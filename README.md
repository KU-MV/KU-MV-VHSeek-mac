<p align="center">
  <img src="docs/assets/song_lab_logo.png" alt="Song Lab, Hantavirus Genomics and Epidemiology" width="140">
</p>

<h1 align="center">KU-MV-VHSeek-mac</h1>

Setup scripts and a single-command runner for using **VHSeek** (virus host
association prediction) on Apple Silicon Macs.

Maintained for internal use by the Song Lab, Institute for Viral Diseases,
Korea University College of Medicine.

---

**Role of this document: the workflow. What you do, in what order, to get from
virus sequences to a host hypothesis.** Every option and the full guidance on
reading a result are in `docs/SOP.md`; what differs from upstream and the
evidence that results are unchanged are in `docs/MACOS_PORT.md`.

This repository is a macOS port of **VHSeek** (Liu *et al.*, *Nature
Communications*, 2026). The method, the trained models and all code in
`system/` are the work of the original authors, released under the MIT license.
One line was changed so that the pipeline runs on Apple Silicon; nothing else
was altered. **If you use this, cite the original paper, not this repository**
(see [Citation](#citation)).

Upstream: https://github.com/maovshao/VHSeek

## Quick start

### First time on this Mac

**0. Check the chip.** `uname -m` must print `arm64`. This package needs an
Apple Silicon Mac (M1 or later). It cannot run on an Intel Mac, because PyTorch
stopped publishing macOS Intel builds after version 2.2.2, so the install in
step 3 has nothing to fetch. On an Intel Mac, run the upstream tool on a Linux
machine instead.

**1. Install conda**, if `conda --version` prints nothing.

```bash
curl -O https://repo.anaconda.com/miniconda/Miniconda3-latest-MacOSX-arm64.sh
bash Miniconda3-latest-MacOSX-arm64.sh
```

Answer `yes` when it offers to initialise the shell, then **close the terminal
and open a new one**. `conda` is not on the path until you do.

**2. Get the package.**

```bash
git clone https://github.com/KU-MV/KU-MV-VHSeek-mac.git
cd KU-MV-VHSeek-mac
```

macOS asks to install the command line developer tools the first time `git`
runs. Accept, wait for it to finish, then run the command again.

**3. Create the environment and install.** About 10 minutes.

```bash
conda create -y -n vhseek python=3.12
conda activate vhseek
bash system/lib/install.sh
```

It ends with `7 of 7 imports available`. Anything else is a failure and the
script names it; do not continue past it.

The install is version-controlled on purpose. Two packages are held at exact
versions because the pipeline does not import without them, and torch is held at
the version every figure in `docs/VALIDATION.md` was measured on. If that torch
build is unavailable for your Mac the script says so and installs the current
release instead.

**4. Check the installation.** Under a minute.

```bash
bash setup.sh
```

**5. Validate.** About 15 minutes the first time, because the two foundation
models are downloaded. This runs the authors' own example and compares the
predictions against the results they published with the paper.

```bash
bash validate.sh
```

It ends with `Validation passed`. If it does not, stop and read
`docs/VALIDATION.md` rather than running your own data.

### Every run after that

Put your sequences in `input/genome.fasta` and `input/protein.fasta`, then:

```bash
conda activate vhseek
bash run.sh
open output/latest/REPORT.md
```

About 27 min for 21 viruses. The models are already downloaded by then.

Everything below explains those commands.

## Requirements

| | |
|---|---|
| OS | macOS on Apple Silicon (M1 or later). Verified on an M3 Pro, 36 GB. Intel Macs are **not supported**: PyTorch publishes no macOS Intel build after 2.2.2. |
| Python | 3.12, installed by conda in step 3 |
| GPU | not required. Prediction runs on CPU, and the macOS GPU (MPS) is not used. |
| Disk | about 7.3 GB: 46 MB package, 2.3 GB conda environment, 4.9 GB model cache in `~/.cache` (2.5 GB AIDO.DNA, 2.4 GB ESM2) |
| Network | needed for the install and for the first run, which downloads the two foundation models. Later runs work offline. |
| Time | install about 10 min, validation about 15 min, then about 27 min for 21 viruses |

The package itself holds everything needed for prediction: the authors' model
weights, the host label index and the taxonomy. The 7.4 GB Zenodo data release
is for reproducing the paper's figures and is **not** required to run this.

## What the method does

VHSeek converts a virus sequence into a numeric vector with a foundation model,
then scores 7,463 candidate host taxa with a classifier the authors trained
on VHDB. It is a trained classifier, not a similarity search: no reference
sequence is consulted at prediction time.

Embedding is the expensive step; prediction itself takes seconds. And a
prediction is only as good as VHDB's coverage of that virus lineage, so the
output is a hypothesis to test, not an answer.

## Input format

```
input/genome.fasta     one nucleotide sequence per virus    >VirusName
input/protein.fasta    one or more per virus                >ProteinID VirusName
```

```
genome.fasta     >example_1
protein.fasta    >example_1_L example_1
                  |           |
                  protein ID  virus name, byte-identical to the genome header
```

Use whatever virus names you like; `example_1`, `example_2` and so on are used
throughout this documentation so that the format, not the organism, is what you
read.

Protein IDs must be unique; duplicates silently overwrite. Segments of one virus
all carry the same virus name and are averaged into one virus. Either file alone
works: genome only runs the nucleotide model, protein only the protein model.
`run.sh` validates all of this before doing any work. Full rules in
`docs/SOP.md` section 4.

## What you get

With both input files present, all three of the authors' models run and each
writes its own output pair. The combined model is the primary result.

| Model | Input | Output files |
|---|---|---|
| `vhseek` | protein 1280 + nucleotide 1024 = 2304 | `vhseek_*` |
| `vhseek_aido_300` | nucleotide 1024 | `vhseek_aido_300_*` |
| `vhseek_esm2_650` | protein 1280 | `vhseek_esm2_650_*` |

`REPORT.md` is the report for the run: input files, one section per model with
a per-virus table, the full ranking under each, and the citation. Sections are
titled in plain words, combined first:

```
PRIMARY RESULT -- combined model (protein 1280 + nucleotide 1024)
cross-check    -- nucleotide only (AIDO.DNA 300M)
cross-check    -- protein only (ESM2 650M)
```

**Read the primary block.** The two cross-checks are there to show whether the
models agree; an axis the primary leaves empty but a cross-check scores high is
worth following up. See `docs/SOP.md` section 6.0.

## Caution

Scores are **not calibrated probabilities**. 1.000 means >= 0.9995, and scores do
not sum to 1. Upper-rank scores are the maximum over the predicted host labels
that map to that rank, and the label space spans every rank, so an upper rank
can carry evidence of its own and can exceed every species listed. Read every
rank, check `vhseek_probability` when an upper rank leads, and treat
the result as a first hypothesis to confirm by trapping, serology or receptor
work. Interpretation guidance in `docs/SOP.md` section 6.

## Changing the input

Replace or edit the two files in `input/` however you like and run again. Every
run reads `input/` as it stands and embeds all of it, so there is nothing to
invalidate and no flag to remember.

Every run writes a new `output/<timestamp>/` and never overwrites an earlier
one. `output/latest` points at the most recent.

## Layout

```
KU-MV-VHSeek-mac/
├── setup.sh        install check, once
├── validate.sh     reproducibility check, once
├── run.sh          per analysis
├── LICENSE         upstream MIT notice, reproduced verbatim
├── input/          <- your sequences
├── output/         <- results, one folder per run
├── reference/      the authors' example input and their published result
├── docs/           CONCEPT.md, SOP.md, VALIDATION.md, MACOS_PORT.md
│   └── assets/     lab logo used by this page
└── system/         authors' code and model weights; do not edit
```

`system/` holds the authors' inference code, model weights (45 MB), and the host
label index and taxonomy. Author files are byte-identical to upstream except for
one patched line (`docs/MACOS_PORT.md`).

## If something fails

Read the last line of `output/latest/run.log`; it prints the fix. The common
cases are a missing `conda activate vhseek`, a pyarrow/numpy conflict that
`bash setup.sh` resolves, an out-of-memory kill that `bash run.sh -b 1` avoids,
and virus names that differ between the two FASTA files. Full table in
`docs/SOP.md` section 7.

## Documents

| File | Role |
|---|---|
| `README.md` | this workflow |
| `docs/CONCEPT.md` | how the prediction works, for readers with no computational background |
| `docs/SOP.md` | the tool in full: setup, input, options, interpretation, troubleshooting |
| `docs/VALIDATION.md` | what `validate.sh` checks, and the record of agreement with upstream |
| `docs/MACOS_PORT.md` | what changed from upstream, and proof results are unchanged |

Run `bash run.sh -h` for the full option list.

## Citation

Cite the original work. This port is not a citable method.

> Liu, W., Wang, Y., Fuhrman, J.A. et al. VHSeek: biology foundation
> model-based virus representations revealing virus host associations.
> *Nat Commun* (2026). https://doi.org/10.1038/s41467-026-79392-x

The training and evaluation data are archived separately:
Zenodo, https://doi.org/10.5281/zenodo.18718269

If you additionally need to state which build was used, refer to this
repository alongside the citation above, never in place of it.

## License

MIT, Copyright (c) 2026 Wei Liu. The upstream notice is reproduced verbatim in
`LICENSE` and `system/LICENSE`. The modifications in this repository are
released under the same terms.

Provenance of what is redistributed here, so that this repository can be made
public without a licensing question:

| Component | Origin | Terms |
|---|---|---|
| Inference code, `system/vhseek/` | upstream repository | MIT, as above |
| Model weights, `system/example/model/` | upstream repository | MIT, as above |
| Host index and taxonomy, `system/example/data/util/` | upstream repository | MIT, as above |
| `system/requirements.sh` | upstream repository | MIT, as above |
| `run.sh`, `setup.sh`, `validate.sh`, `system/lib/`, `docs/` | written for this port | MIT, as above |
| `reference/` input and expected output | upstream repository | MIT, as above |

Nothing from the Zenodo data release is redistributed here.

The two foundation models are **not** included in this repository. Each is
downloaded at run time from its own publisher, under its own terms:

| Model | Publisher | Terms |
|---|---|---|
| ESM2 650M, `facebook/esm2_t33_650M_UR50D` | Meta | MIT |
| AIDO.DNA 300M, `genbio-ai/AIDO.DNA-300M` | GenBio AI | GenBio AI Community License |

The AIDO.DNA licence is a community licence rather than a standard open-source
one, so read it before using this tool outside academic research. Nothing in
this repository grants rights to either model.

## Credits

- **Method, models and code**: Liu *et al.*, https://github.com/maovshao/VHSeek
- **Foundation models**: AIDO.DNA 300M (nucleotide) and ESM2 650M
  (`esm2_t33_650M_UR50D`, protein), used as published by their respective
  authors
- **This port**: Institute for Viral Diseases, Korea University College of
  Medicine. Packaging, macOS compatibility fix, input validation and
  documentation only; no change to the method or the trained weights.
