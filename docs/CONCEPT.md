# How VHSeek predicts a host

**Role of this document: the principle behind the numbers.** It assumes no
computational background. For what to type, see `../README.md`; for options and
interpretation rules, `SOP.md`.

## 1. The problem

You have a virus genome and no host. The usual route is to find the closest
known relative and borrow its host. That works when a close relative exists.
It fails for a divergent virus from a new survey, which is exactly the case
where the host matters most.

VHSeek takes a different route. It learns, from thousands of virus and host
pairs already on record, what features of a viral sequence go with what kind of
animal. It then applies that learned pattern to a sequence it has never seen.

## 2. Why this is not a similarity search

BLAST asks: which known sequence does this resemble? The answer is a match, and
no match means no answer.

VHSeek asks: given everything I learned about viral sequences, what host does
this one look like it uses? No reference sequence is consulted at prediction
time. The model has already compressed what it learned into its weights, the
45 MB of numbers in `system/example/model/`.

The practical difference: VHSeek returns a host for a sequence with no close
relative. Whether that host is right is a separate question, and section 6
covers it.

## 3. What an embedding is

The first step turns a sequence into a list of numbers. For the nucleotide
model that list has 1,024 numbers; for the protein model, 1,280.

A useful analogy is a chemical property table. You can describe a compound by
its molecular weight, its logP, its number of hydrogen bond donors and so on.
None of those numbers is the compound, but a compound with a similar set of
numbers tends to behave similarly. An embedding is the same idea with 1,024
properties instead of five, except that nobody chose what the properties mean.
The model worked them out by reading millions of sequences.

What matters for you: two viruses whose embeddings are close together are
viruses the model considers similar in some deep way, which is not the same as
being similar in percent identity.

## 4. The two foundation models

| Model | Reads | Output |
|---|---|---|
| AIDO.DNA 300M | the nucleotide genome | 1,024 numbers |
| ESM2 650M (`esm2_t33_650M_UR50D`) | the protein sequences | 1,280 numbers |

These are general-purpose models. They were not trained on host prediction.
They were trained to read sequences, in the way a language model is trained to
read text, and they are reused here as readers. This is why the first run
downloads about 4.9 GB: those are the readers, not the host predictor.

The two readings are concatenated into 2,304 numbers for the combined model.
Segments of one virus are averaged into one virus before this step.

## 5. The classifier

On top of the embedding sits a small neural network, a three-layer perceptron
of width 960, 480 and 240, followed by a linear classifier. It outputs one score
for each of 7,463 candidate host taxa. That list is fixed; it comes from VHDB,
the virus host database the authors trained on, which spans 4,705 leaf hosts
across Bacteria, Archaea and Eukaryota. The model cannot name a host that is not
on that list.

Note that the hosts are not only animals. Plants, fungi, protists, bacteria and
archaea are all in the label space, which is why a plant can appear in the output
of a virus you know to be animal-derived.

Training used a loss that treats each host independently, so the model is
allowed to say "both bats and humans" rather than being forced to choose. For a
zoonotic virus that is the correct behaviour, and it explains why the scores do
not add up to 1.

## 6. Why the training data sets the limit

The model learned from VHDB. If VHDB records a virus lineage only from human
cases, the model learned that lineage as human-associated, whatever the real
reservoir is.

The authors set this out in the paper's Discussion. VHSeek inherits the biases
of the virus-host annotations in databases such as VHDB, and is constrained by
the host-taxonomy label space fixed during training. Current virus-host datasets
are weighted toward well-studied hosts, so the method performs best on densely
labelled hosts such as *Homo sapiens* and *Escherichia coli*, and performance
decreases as a host label is represented by fewer annotated training viruses.
Short and fragmented contigs are harder for the same reason: both the DNA and
the protein representation carry less information as length and gene content
fall.

Two consequences follow for your own work.

- A lineage recorded in VHDB mainly from clinical cases will tend to return the
  hosts those records name, whatever else infects it in the field.
- A host taxon outside the 7,463-label space cannot be returned at all. A fixed
  checkpoint has no output category for it.

So the question to ask of a result is not only whether it is right, but what the
training data knows about that lineage. You can check that directly: VHDB is
public at https://www.genome.jp/virushostdb/. Looking up your virus and its
close relatives there, before reading the prediction, is the single most useful
habit when working with this tool.

## 7. What a score is, and is not

A score of 0.969 does not mean a 96.9% chance. The numbers are uncalibrated
confidence from a sigmoid, meaning they are ordered correctly but their absolute
values are not probabilities. Three consequences:

- Comparing 0.969 against 0.305 is meaningful; the first is a much stronger call.
- Reading 0.969 as "97% certain" is not meaningful.
- Scores across hosts do not sum to 1. Several hosts scoring high at once is
  normal for a virus with a broad or zoonotic range.

Values are printed to three decimals, so 1.000 means at or above 0.9995, not
exactly 1. The authors used 0.835 as a threshold in the paper.

## 8. How the higher ranks are produced

There are seven ranks: infraspecies, species, genus, family, order, class and
phylum. Infraspecies is the one people forget; it is the rank that produces a
line such as *Escherichia coli* K-12.

The label space spans all of them. Of the 7,463 host labels some are species and
others are strains, genera, families, orders, classes or phyla, because VHDB
records many virus host associations only to a higher taxon. The model scores
every label independently, whatever its rank.

The per-rank table is assembled from the top-scoring labels of a run. Each label
is placed in the rank its taxonomy path gives it, and each rank keeps the highest
score among the labels that reach it. Two things can therefore produce an
upper-rank score, and either may win:

- propagation, when a species label is the highest thing below that rank;
- the rank's own label, when the model scored that taxon directly.

Real output for Hantaan virus 76-118 shows both. Family Muridae reads 0.969,
carried up from *Apodemus agrarius* at 0.969. Genus *Homo* reads 0.824 while
*Homo sapiens* reads 0.823, because the label *Homo* was itself scored 0.824;
propagation alone can never raise a parent above its highest child.

The example is the prototype strain, whose three segments are public RefSeq
reference sequences (the L segment is `NC_005222.1`), so anyone can repeat
this run and get the same numbers. It is not shipped here; only the authors'
three example viruses are, under `reference/`.

An upper rank is therefore not bookkeeping. It can exceed every species in the
table, and where it does the evidence sits at that rank rather than below it. A
class or phylum line of 1.000 is the model's own score for that label, usually
saturated and rarely informative, but it is not an artefact of propagation.

Two patterns are worth acting on: an upper rank that leads with no species near
it, and an empty species line under a family that clears the threshold. In both
the answer lives above species. `vhseek_probability` lists the predicted labels
with their own ranks and is the file to read when either appears.

## 9. Why three models are reported

Every run reports all three branches, with the combined model first.

The combined model is the method the authors benchmark, and it is the one to
read as the answer. The two single-branch models are the authors' own ablations,
published to show what each input contributes. Reporting all three costs nothing
once the embeddings exist, because prediction itself takes seconds.

They can disagree, and a disagreement tells you something about your input
rather than about the method. The nucleotide branch depends on genome
composition and length; the protein branch depends on the proteins you supplied.
An incomplete, truncated or mis-assigned protein set moves the protein branch
and leaves the nucleotide branch where it was. Seeing which branch moved is
often the fastest way to find a problem in the input.

Where all three point the same way, the call is as solid as this method gets.
Where they do not, treat the combined block as the answer and the spread as a
reason to look at the input, at VHDB coverage for that lineage, and at section 7
on what the scores do and do not mean.

## 10. What to do with a prediction

A prediction is a hypothesis with a testable consequence, not a result. It tells
you which animal to trap, which serum panel to run, or which receptor to clone
first. Confirmation comes from the bench.

State in any manuscript that the host was predicted computationally, name the
tool and version, and cite the original paper. The citation is in
`../README.md`.
