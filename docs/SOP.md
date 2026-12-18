# Standard Operating Procedure

**Role of this document: the tool in full.** How the method works, every
install step, the complete input rules, every option, how to interpret a score,
and what to do when something fails. Written so that a reader with no
bioinformatics background can follow it.

For the short version, the order of operations alone, read `README.md`. For what
differs from the upstream repository, read `MACOS_PORT.md`.

Figures quoted in this document come from runs on published virus sequences.

## 1. What the tool does

It reads a virus sequence and scores 7,463 candidate host taxa.

### 1.1 Embeddings

A computer cannot compare `ATGCGT...` directly, so each sequence is converted
into a fixed-length vector of numbers. That vector is the embedding.

| Input | Foundation model | Output |
|---|---|---|
| nucleotide | AIDO.DNA 300M | 1,024 numbers |
| amino acid | ESM2 650M | 1,280 numbers |

Concatenated, that is 2,304 numbers per virus. The order is fixed: **protein
(1,280) then nucleotide (1,024)**, as in `util.py:merge_embedding`. The model
weights were trained in that order, so swapping it destroys the result.

Think of the sequence as a long sentence and the embedding as its coordinates.
Similar sequences land near each other.

### 1.2 The classifier

A three-layer perceptron (960, 480, 240) and a linear classifier map those
2,304 numbers to a score per host. The
weights were trained by the authors on VHDB (27,296 viruses) and ship in
`system/example/model/`.

Two consequences:

1. **Your sequences need new embeddings.** The embeddings the authors ship are
   inputs for their own example.
2. **Generating them cannot damage anything.** Inference never reads the
   authors' embedding files. The training knowledge lives in the weights. This
   is a trained classifier, not a BLAST-style search against reference
   sequences.

### 1.3 Branches

| Branch | Input | Model | Input dimension |
|---|---|---|---|
| full | nucleotide + protein | `vhseek` | 2304 |
| DNA only | nucleotide | `vhseek_aido_300` | 1024 |
| protein only | protein | `vhseek_esm2_650` | 1280 |

The authors trained the three separately, so each takes a different input width.
`run.sh` predicts with every branch the input supports and writes one output
pair per model, the combined model first. With both files present that is three
pairs; with one file, one pair. The combined model is the primary result and the
most accurate; the single-input models are there for comparison.

## 2. Pipeline

```
your two FASTA files
      |
 [1] validate        headers, duplicate IDs, name matching
 [2] DNA embedding   AIDO.DNA 300M       (slowest step)
 [3] protein embedding  ESM2 650M
 [4] merge           protein 1280 + nucleotide 1024 = 2304
 [5] predict         MLP -> 7,463 host scores
 [6] transfer        species / genus / family / order / class / phylum
      |
  result files
```

`bash run.sh` performs all six steps.

## 3. Setup (first time only)

### 3.1 The package

Self-contained. No need to clone upstream or download the 7.4 GB Zenodo
dataset; model weights, host index and taxonomy are included. Layout is in
`README.md`; what was included and dropped is in `docs/MACOS_PORT.md` section 2.

### 3.2 conda environment

```bash
conda create -y -n vhseek python=3.12
conda activate vhseek
bash system/lib/install.sh
```

Python 3.12, matching the authors' README.

### 3.3 Pin the environment

```bash
bash setup.sh
```

Pins the package versions macOS needs, confirms the two import paths the
pipeline uses, and checks the package files. Under a minute. "Setup complete"
means you are ready.

Upstream targets Linux with NVIDIA GPUs and fails in two places on macOS; see
`MACOS_PORT.md`. The DataLoader patch is **already applied** here
(`system/vhseek/esm_embedding_generate.py`). Apply
`docs/01_esm_num_workers.patch` only if you work directly in the upstream repo.

Equivalence with upstream is recorded in `MACOS_PORT.md` section 5. The
authors' example data and their published result ship under `reference/`, so
`bash validate.sh` repeats that comparison on your own machine at any time.
`setup.sh` does not run it, because it takes about fifteen minutes.

### 3.4 Foundation model download

The first run downloads AIDO.DNA 300M and ESM2 650M into `~/.cache`, where they
occupy about 2.5 GB and 2.4 GB respectively,
outside this package, so the first run needs network access. Later runs reuse
that download.

## 4. Input format

### 4.1 Where

```
input/genome.fasta     nucleotide
input/protein.fasta    amino acid
```

Replace these two files. Either one alone also works.

### 4.2 Headers

This is where most failures come from.

**Genome.** The whole header is the virus name.

```
>example_1
TAGTAGTAGACTCCTTGAAAAGCTACTACGAGAAAAGCTGGACAAGAGTGTC...
```

**Protein.** Text before the first space is the protein ID; everything after it
is the virus name.

```
>example_1_L example_1
MDSKTLSVLQEFAFLSKMQSTLHSSVSSLVHSQ...
```

Four rules:

1. The virus name must match the genome header **byte for byte**
2. Protein IDs must be unique across the file; duplicates silently overwrite
3. Every protein header needs at least one space
4. Spaces inside a virus name are fine; different spacing, case or hyphenation
   makes it a different virus

Fix duplicate IDs automatically:

```bash
python system/lib/fix_protein_ids.py input/protein.fasta
```

### 4.3 Segmented genomes

Give every segment the same virus name. They are averaged into one virus.
AIDO chunks sequences at 4,000 bp, pools each chunk, then averages per virus.

## 5. Running

### 5.1 Normal

```bash
cd ~/VHSeek_for_Mac
conda activate vhseek
bash run.sh
```

### 5.2 Options

| Option | Meaning | Default |
|---|---|---|
| `-g <file>` | genome FASTA path | `input/genome.fasta` |
| `-p <file>` | protein FASTA path | `input/protein.fasta` |
| `-o <dir>` | output directory | `output/<timestamp>` |
| `-b <int>` | DNA batch size | 1 |
| `-t <float>` | confidence threshold | none (paper uses 0.835) |
| `-h` | help | |

Raise `-b` only if you have memory to spare. On Apple Silicon unified memory,
1 is safe.

### 5.3 Timing

Apple Silicon, CPU, 21 viruses, 115 chunks.

| Step | Time |
|---|---|
| DNA embedding | 24 min, proportional to total genome length |
| protein embedding | 2.5 min |
| merge + predict | under 1 min |

Every run embeds the whole of `input/` as it stands, so replacing or editing the
input needs no extra flag and cannot reuse anything stale.

### 5.4 Output

```
output/<timestamp>/
├── REPORT.md         <- read this first
├── result/
│   ├── vhseek_label_transfer              per-rank table, combined model
│   ├── vhseek_probability                 raw output, all 7,463 hosts
│   ├── vhseek_aido_300_label_transfer     nucleotide-only model
│   ├── vhseek_aido_300_probability
│   ├── vhseek_esm2_650_label_transfer     protein-only model
│   └── vhseek_esm2_650_probability
└── run.log
```

Filenames are prefixed with the model name, as the authors' code does. With one
input file only that model's pair appears. `REPORT.md` covers every model that
ran, combined first. Embeddings are intermediate and are discarded
when the run finishes.

`output/latest` points at the most recent run. Run folders are never
overwritten. `.setup/` holds the install-check artifacts and is not an analysis
result.

## 6. Interpreting results

### 6.0 Which block to read

`REPORT.md` holds one section per model, each titled in plain words:

```
PRIMARY RESULT -- combined model (protein 1280 + nucleotide 1024)
cross-check    -- nucleotide only (AIDO.DNA 300M)
cross-check    -- protein only (ESM2 650M)
```

Read the **primary** block. It is the authors' combined model, the most accurate
of the three, and the one their paper reports. The file is
`result/vhseek_label_transfer`: the model name carries no suffix, which is why
the block titles spell it out.

The two cross-check blocks are the authors' own single-branch ablations. Use
them to see how much of the answer rests on each input.

- Where all three blocks agree, the call rests on both signals.
- Where they diverge, check the input first. The nucleotide branch depends on
  genome composition and length, the protein branch on the proteins supplied, so
  an incomplete or mis-assigned protein set moves one branch and not the other.
- An axis the primary block leaves empty but a cross-check scores is worth
  noting as a follow-up question, not as a correction to the primary block.

So the primary block is read first; the cross-checks say how much of it rests on
each input.

### 6.1 Score semantics

| Property | Value |
|---|---|
| range | 0.000 to 1.000 |
| nature | **not a calibrated probability**; an uncalibrated confidence score |
| sum | does not sum to 1; multi-label problem, a virus may have several hosts |
| 1.000 | rounded to 3 decimals, so >= 0.9995 |
| threshold | 0.835 from the paper, not 0.5 |

### 6.2 How upper ranks are produced

Upper-rank scores are the maximum over the predicted host labels that map to
that rank. The 7,463-label space spans every rank, because VHDB records many
associations only to a higher taxon, so a rank can be filled either by
propagation from a species label or by its own label scored directly.

Real output for Hantaan virus 76-118:

```
species              genus              family
Apodemus agrarius 0.969 -> Apodemus 0.969 -> Muridae 0.969
Homo sapiens      0.823 -> Homo 0.824     -> Hominidae 0.824
```

Muridae 0.969 is *Apodemus agrarius* carried up. *Homo* 0.824 above
*Homo sapiens* 0.823 is not: the label *Homo* was scored 0.824 in its own right,
and propagation can never raise a parent above its highest child.

The example is the prototype strain, whose three segments are public RefSeq
reference sequences (the L segment is `NC_005222.1`), so anyone can repeat
this run and get the same numbers. It is not shipped here; only the authors'
three example viruses are, under `reference/`.

So an upper rank may hold evidence the ranks below it do not. Where an upper
rank leads with no species near it, read `vhseek_probability`, which lists the
predicted labels with their own ranks.

### 6.3 Practical guidance

1. **Do not read the top species alone.** Where an upper rank was filled by
   propagation it repeats the species and adds nothing; where it was scored
   directly it is separate evidence. `vhseek_probability` tells the two apart.
2. **Remember what the label space is.** The 7,463 host taxa come from VHDB.
   The authors note in the paper that the method inherits that database's
   biases and performs best on densely labelled hosts. VHDB is public at
   https://www.genome.jp/virushostdb/, so a lineage's coverage can be checked
   directly.
3. **Treat a prediction as a candidate.** The authors describe the output as
   candidates for downstream validation. Confirm by trapping, serology or
   receptor work.

### 6.4 Re-render the summary

```bash
python system/lib/summarize.py output/latest/result/vhseek_label_transfer
```

## 7. Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `torch not found` | environment not active | `conda activate vhseek` |
| `No module named 'docstring_inheritance.docstring_inheritors'` | undeclared version constraint | `bash system/lib/install.sh` |
| `refusing to install into 'base'` | no dedicated environment | `conda create -y -n vhseek python=3.12`, then activate it |
| `pyarrow requires NumPy 2.0 or newer` | package version conflict | `bash setup.sh` |
| `Can't get local object ... collate` | macOS multiprocessing | apply `docs/01_esm_num_workers.patch` |
| `zsh: killed` | out of memory | `bash run.sh -b 1` |
| virus name mismatch | headers differ | make names byte-identical |
| duplicate protein IDs | IDs collide | `python system/lib/fix_protein_ids.py` |
| empty result | virus names differ between the two FASTA files | make the names byte-identical |

On failure, read the last line of `run.log`. It prints the fix.

## 8. Reproducibility

This package does not change the authors' results. The measurements are in
`MACOS_PORT.md` section 5.

To confirm your own run is reproducible, run the same input twice and compare:

```bash
bash run.sh -o output/run1
bash run.sh -o output/run2
shasum output/run1/result/* output/run2/result/*
```

Matching hash pairs confirm it.
