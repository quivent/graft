# Routing table layout

How small the dispatch structure can get for a namespace of 1163 commands,
and what each reduction costs. Sizes are computed, not measured; the only
measured figure on this page is the 4.5 ns probe from spec/09.

## 1. Three independent observations

**Position is free entropy.** A slot found at index i in a table of 2^k
slots has already been selected by k bits of the key hash. Storing those
bits in the slot stores them twice. A table of 2,048 slots carries 11 bits
for nothing, so only the remaining bits need a home.

**A stored hash is a filter, not an identifier.** Correctness comes from the
confirming string compare on a hit. Shrinking the stored tag therefore does
not produce wrong answers, only additional compares. That converts a
correctness parameter into a performance one, which can then be tuned.

**A second hash buys occupancy, not discrimination.** Cuckoo placement with
two candidate buckets sustains ~0.95 load where linear probing needs ~0.5,
so the table holds the same keys in about half the slots.

## 2. What a tag costs

Extra confirming compares per lookup, linear probing at load 0.5
(approx. 1.5 probes), tag width f:

| Tag | Stored | Extra compares | Added latency at 5 ns/compare |
|---|---|---|---|
| 32 bits | 4.0 B | 0.0000 | 0.00 ns |
| 16 bits | 2.0 B | 0.0000 | 0.00 ns |
| 8 bits | 1.0 B | 0.0059 | 0.03 ns |
| 4 bits | 0.5 B | 0.0938 | 0.47 ns |
| 0 bits | 0.0 B | 1.5000 | 7.50 ns |

At 8 bits the tag costs 0.03 ns and saves 3 bytes per slot against a full
32-bit hash. At 4 bits it costs 0.5 ns. At 0 bits every probe pays a
compare, which roughly doubles a 4.5 ns lookup, so the tag earns its byte.

## 3. Candidate layouts

Every slot must carry enough to (a) reach the object and (b) confirm the
name: a blob offset for the name, a target, and a kind. A tag is optional.

| Layout | Slot | Slots | Table | Aux | Total | vs A |
|---|---|---|---|---|---|---|
| A  linear probe, u32 hash stored | 8 B | 2326 | 18608 B | 0 B | **18608 B** | 1.00x |
| B  linear probe, 8-bit tag | 6 B | 2326 | 13956 B | 0 B | **13956 B** | 1.33x |
| C  cuckoo, 2 hashes, 8-bit tag | 6 B | 1224 | 7344 B | 0 B | **7344 B** | 2.53x |
| D  minimal perfect hash, no tag | 5 B | 1163 | 5815 B | 436 B | **6251 B** | 2.98x |

D carries an auxiliary structure because a minimal perfect hash needs one:
modern constructions (RecSplit, BBHash, CHD) cost roughly 2--3 bits per key,
taken here as 3.

## 4. Why D also has the lowest collision rate

| Layout | Intra-set collisions | Confirming compares |
|---|---|---|
| A | 1.6e-04 by hash | ~1.5 per lookup |
| B | 2.6e+00 by tag+position | ~1.5 per lookup |
| C | 2.6e+00 by tag+position | ~1.0 per lookup |
| D | **zero, by construction** | exactly 1 per lookup |

A minimal perfect hash maps the known key set injectively onto
0..1162. There are no collisions among the 1163 names because the function is
built from them. A key that is not in the set maps somewhere arbitrary, so
the confirming compare is still required, but it is required exactly once.

This is the answer to wanting both halves: the smallest structure is also
the one with no collisions, because it is built for a set that is known in
advance. That is exactly the situation here. A namespace is compiled once
and read on every invocation.

## 5. Against what exists

| | Bytes | Ratio |
|---|---|---|
| manifests today, text | 115824 | 1.0x |
| A, u32 hash | 18608 | 6.2x |
| D, minimal perfect hash | 6251 | 18.5x |

And the whole 1163-command routing structure at layout D is 6251 bytes,
which is 9.5% of a 64 KB L1 data cache.

## 6. What this does not solve

The name and description blobs are untouched by any of this: roughly 9.7 KB
of names and 9 KB of descriptions. They are cold, read only by help and by
the confirming compare, but they are still the larger half. The description
blob remains the worst byte-for-byte value in the format, since it is
currently generated from the name.

A minimal perfect hash must also be rebuilt whenever the key set changes,
which makes installation slightly more expensive and incremental update
impossible without a rebuild. For a namespace compiled on `:add` this is
the right trade; for one mutated constantly it would not be.
