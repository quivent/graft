# Field entropy

What each part of a manifest record represents, the size of the space its
encoding can address, the size of the population actually in it, and the
difference. Measured against the corpus: 1163 records across four nodes,
1152 distinct names, 27 distinct digests, 808 objects in the store.

## 1. Per field

| Field | Encoded | Space addressed | Population | Needed | Wasted |
|---|---|---|---|---|---|
| `kind` | 40 b | 26^4 = 4.6e5 | 4 in use | 2.0 b | 38 b |
| `name` | 67 b | 38^64 = 1.4e101 | 1152 distinct | 10.2 b | 57 b |
| `digest` | 544 b | 2^256 = 1.2e77 | 27 in node, 808 in store | 4.8 b | 539 b |
| `size` | 62 b | 10^7 | recoverable by stat() | 0.0 b | 62 b |
| `argv[0]` | 67 b | 38^64 | derivable, 169/169 | 1.0 b | 66 b |
| `desc` | 60 b | printable^n | generated from name | 0.0 b | 60 b |
| `separators` | 48 b | 1 | 1 | 0.0 b | 48 b |
| **total** | **888 b** | | | **17.9 b** | **870 b** |

A record spends 888 bits to carry 17.9 bits. The encoding is 50x larger
than the information, and that is before considering that a name must also
be *displayed*, which is the one place a full string is genuinely required.

## 2. The two jobs a name does

A name is used for two unrelated purposes, and conflating them is why the
record is wide.

- **Distinguish**, at dispatch. 1152 distinct names need 10.2 bits. A 32-bit
  hash collides with probability 1152^2 / 2^33 = 1.5e-04, and a string compare
  on a hit removes even that.
- **Display**, in help. Requires the string: 7.4 bytes on average.

Only the first is on the dispatch path. Separating them lets the structure
you touch to route a command stay small enough to sit in cache, while the
strings live somewhere only help reads.

## 3. Proposed split

### Hot: one fixed 8-byte slot per command

```
u32  name_hash     distinguishes 1,152 names; p(collision) 1.5e-4, confirmed by strcmp
u16  target        index into the digest table, or offset for a ref path
u8   kind+flags    2 bits of kind, 1 bit has-arg0, 5 spare
u8   name_len      length for the confirming compare
```

| Commands | Hot table | Fits in |
|---|---|---|
| 256 | 2048 B | one 4 KB page |
| 512 | 4096 B | one 4 KB page |
| 1163 | 9304 B | L1 data cache (64 KB) |
| 4096 | 32768 B | L1 data cache (64 KB) |
| 8192 | 65536 B | L1 data cache (64 KB) |

The whole 1163-command corpus routes from 9304 bytes.

### Cold: touched only by help and verification

| Part | Size | Note |
|---|---|---|
| digest table | 432 B | 27 distinct x 16 B truncated |
| name blob | 9676 B | 1152 names, avg 7.4 + NUL |
| desc blob | 9885 B | only if authored; currently generated |
| **total cold** | **19993 B** | |

## 4. Against what exists

| | Bytes | Ratio |
|---|---|---|
| manifests today, all four nodes | 115824 | 1.00x |
| proposed hot + cold | 29297 | 3.95x |
| proposed hot only, which is the dispatch path | 9304 | 12.4x |

The second row is the honest comparison for storage. The third is the one
that matters for dispatch, because the cold half is never read to route a
command, only to explain one.

## 5. Where the remaining waste is

- `desc` is 9885 bytes of the cold half and is currently generated as
  `"git " . name`, carrying no information. It earns its place only when a
  human writes it, and no generator can.
- `name_hash` at 32 bits addresses 4.3e9 for a population of 1152. 16 bits
  would collide at 10.12, which is too often; 24 bits collides at 4.0e-02 and
  would save 1 byte per slot at the cost of more confirming compares.
- The digest table addresses 2^128 truncated, for 27 entries. Truncating
  further trades against store-wide collision safety, not node-local.
