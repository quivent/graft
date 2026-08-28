# Digest encodings

Reference data for choosing how a manifest stores an object digest.
Every digest below is real: taken from the graft corpus store (BLAKE3-256)
or from a git repository holding the same 169 binaries (SHA-1).

Today graft uses row 2, lowercase hex, which is the worst printable option
on this page and 55.8% of a 169-record manifest.

## 1. Size, both digest widths

| Encoding | BLAKE3-256 | SHA-1 | vs raw | Notes |
|---|---|---|---|---|
| 1. raw bytes | 32 B | 20 B | 1.00x | binary, unprintable |
| 2. hex (current) | 64 B | 40 B | 2.00x | graft today |
| 3. HEX upper | 64 B | 40 B | 2.00x |  |
| 4. base32 RFC4648 | 52 B | 32 B | 1.62x | case-insensitive, filesystem-safe |
| 5. base64url | 43 B | 27 B | 1.34x | unpadded, URL-safe |
| 6. z85 | 40 B | 25 B | 1.25x | ASCII85 variant, densest printable |
| 7. base58 | 44 B | 27 B | 1.38x | no 0/O/I/l, human-transcribable |

## 2. Ten BLAKE3-256 digests, seven encodings each

Objects actually present in the corpus store.

### 1

```
1. raw bytes        32  G.^.;....k1........h#.9..P.....|
2. hex (current)    64  47b65e9a3bbce084196b3190fdae8ef9aaf31e68239a39059d509a9f07d9ac7c
3. HEX upper        64  47B65E9A3BBCE084196B3190FDAE8EF9AAF31E68239A39059D509A9F07D9AC7C
4. base32 RFC4648   52  I63F5GR3XTQIIGLLGGIP3LUO7GVPGHTIEONDSBM5KCNJ6B6ZVR6A
5. base64url        43  R7Zemju84IQZazGQ_a6O-arzHmgjmjkFnVCanwfZrHw
6. z85              40  n48-)jg%H88ey%*@JqgRS}doBbBQQ@OLU=E2IDha
7. base58           44  5pwEdqQ8kJkXnZE4WxYaUdc7exSCMnGKfTmdqZE9Pncj
```

### 2

```
1. raw bytes        32  hL...'.W...<.R0...3.s.U...a.g.8.
2. hex (current)    64  684cdfd1f5270a5789cfde3cf95230199ebc33c373f555dcb380618a678d389b
3. HEX upper        64  684CDFD1F5270A5789CFDE3CF95230199EBC33C373F555DCB380618A678D389B
4. base32 RFC4648   52  NBGN7UPVE4FFPCOP3Y6PSURQDGPLYM6DOP2VLXFTQBQYUZ4NHCNQ
5. base64url        43  aEzf0fUnCleJz948-VIwGZ68M8Nz9VXcs4BhimeNOJs
6. z85              40  xIvsh]^p8FIo>3v}be):P1D>%Bm&L*VW=Fwxn[)u
7. base58           44  829PYChhNfqedFqvDGySyWLgfGv2B7yWvPCbdthBQEbU
```

### 3

```
1. raw bytes        32  V.Kd.Ni.C6.....-..r....h.....V5K
2. hex (current)    64  56144b64fa4e6905433681bd03daae2d98db72078f8af068d6decaffd156354b
3. HEX upper        64  56144B64FA4E6905433681BD03DAAE2D98DB72078F8AF068D6DECAFFD156354B
4. base32 RFC4648   52  KYKEWZH2JZUQKQZWQG6QHWVOFWMNW4QHR6FPA2GW33FP7UKWGVFQ
5. base64url        43  VhRLZPpOaQVDNoG9A9quLZjbcgePivBo1t7K_9FWNUs
6. z85              40  rUOhq}C7-dlPfIe1ko[fNa(S^KbABu/51NH^n&a$
7. base58           44  6o21caELLHdAY6jCE96m19HZPUkXLDL3LuPjhRqDXww8
```

### 4

```
1. raw bytes        32  ...J,...s..t...|......cH...p....
2. hex (current)    64  02f9994a2cc1cbfb73b9c774be860e7cfa1d05efe61b634803d6907019f2f211
3. HEX upper        64  02F9994A2CC1CBFB73B9C774BE860E7CFA1D05EFE61B634803D6907019F2F211
4. base32 RFC4648   52  AL4ZSSRMYHF7W45ZY52L5BQOPT5B2BPP4YNWGSAD22IHAGPS6IIQ
5. base64url        43  AvmZSizBy_tzucd0voYOfPodBe_mG2NIA9aQcBny8hE
6. z85              40  0@nlRewYKbBgGtkZj)bB}w/+d<@m/31j&MM8s)tg
7. base58           43  CcZazaeGqfSX1V96f2EAmeMKj7N4GW15mb8HB4s7Epg
```

### 5

```
1. raw bytes        32  .m..ak..],..(..u..X.eI.UU]..[...
2. hex (current)    64  a36d899a616bf0015d2cefb628808e75b7bb58fe6549b155555dc4e75ba08d2e
3. HEX upper        64  A36D899A616BF0015D2CEFB628808E75B7BB58FE6549B155555DC4E75BA08D2E
4. base32 RFC4648   52  UNWYTGTBNPYACXJM563CRAEOOW33WWH6MVE3CVKVLXCOOW5ARUXA
5. base64url        43  o22JmmFr8AFdLO-2KICOdbe7WP5lSbFVVV3E51ugjS4
6. z85              40  QIU<RvqCukt}CDMd1Et2X4t=wwL6dbrB9MatCc%d
7. base58           44  BzxLA1qnTHQ2nrqvFpWcmtsGT26wiCpkHY89LgSD9Hqo
```

### 6

```
1. raw bytes        32  .T...l......[.'Z...).\....Gh....
2. hex (current)    64  be54e0cc8e6c0fe0a4b4f40c5b86275ae7b3e629cd5ca88d9a8d4768b21cb1d0
3. HEX upper        64  BE54E0CC8E6C0FE0A4B4F40C5B86275AE7B3E629CD5CA88D9A8D4768B21CB1D0
4. base32 RFC4648   52  XZKOBTEONQH6BJFU6QGFXBRHLLT3HZRJZVOKRDM2RVDWRMQ4WHIA
5. base64url        43  vlTgzI5sD-CktPQMW4YnWuez5inNXKiNmo1HaLIcsdA
6. z85              40  ZeT4mJ+/l:Q{P+5tzsIe>D<q1=0mibNVf*JVk*c@
7. base58           44  DoyXhHGiLfzUJopG5x4PaKTqu6N2LKK79eh5ZLF21GAT
```

### 7

```
1. raw bytes        32  ....fy..`.wWtF(k>.>.......)p..Dj
2. hex (current)    64  dfb3fd906679010d60ec77577446286b3e1c3e95ff9ba3ece8192970b009446a
3. HEX upper        64  DFB3FD906679010D60EC77577446286B3E1C3E95FF9BA3ECE8192970B009446A
4. base32 RFC4648   52  36Z73EDGPEAQ2YHMO5LXIRRINM7BYPUV76N2H3HIDEUXBMAJIRVA
5. base64url        43  37P9kGZ5AQ1g7HdXdEYoaz4cPpX_m6Ps6BkpcLAJRGo
6. z85              40  ?)royw{By^vc&8sBvEV]j@=+K%c]!I>OU**UN9Zj
7. base58           44  G4F6s6PqvsVVMjaQLZr8merLdErrrkeQ9gpsYSPdsQCZ
```

### 8

```
1. raw bytes        32  ..m.#ONzI.`g...7..;n...!..@;.mm.
2. hex (current)    64  b4f26dd5234f4e7a49df60679bf3c73784a43b6ea3efdd2105c3403bae6d6dea
3. HEX upper        64  B4F26DD5234F4E7A49DF60679BF3C73784A43B6EA3EFDD2105C3403BAE6D6DEA
4. base32 RFC4648   52  WTZG3VJDJ5HHUSO7MBTZX46HG6CKIO3OUPX52IIFYNADXLTNNXVA
5. base64url        43  tPJt1SNPTnpJ32Bnm_PHN4SkO26j790hBcNAO65tbeo
6. z85              40  Wdn7:btR6Xn-9]*OaBVVGRQXEQWN1Z1&AO!U5e4v
7. base58           44  DBLnt8vVqEpE5gmkDCT1edc6V6Gp2epzEJoQRaZQpT6R
```

### 9

```
1. raw bytes        32  ..,V^.&0...&..._q.P9k..)...X;..K
2. hex (current)    64  e5be2c565e82263017eff726eb87d15f71d350396bc00f29eb8ad0583b0e024b
3. HEX upper        64  E5BE2C565E82263017EFF726EB87D15F71D350396BC00F29EB8AD0583B0E024B
4. base32 RFC4648   52  4W7CYVS6QITDAF7P64TOXB6RL5Y5GUBZNPAA6KPLRLIFQOYOAJFQ
5. base64url        43  5b4sVl6CJjAX7_cm64fRX3HTUDlrwA8p64rQWDsOAks
6. z85              40  <?roDuv<HT7W}8B(XA>{ANN-AyRQDf(X:4>i$qr+
7. base58           44  GTpZ52wvRvDUSdLngAXiBAJCsHJHSFuKRK8KuxFy3Hb8
```

### 10

```
1. raw bytes        32  .....V..K.....#..wfT..!....#..z.
2. hex (current)    64  f4b9f71e1056cbb74bb00cce17fe23c5d17766541b81219fe4f0d323e6b47ab0
3. HEX upper        64  F4B9F71E1056CBB74BB00CCE17FE23C5D17766541B81219FE4F0D323E6B47AB0
4. base32 RFC4648   52  6S47OHQQK3F3OS5QBTHBP7RDYXIXOZSUDOASDH7E6DJSHZVUPKYA
5. base64url        43  9Ln3HhBWy7dLsAzOF_4jxdF3ZlQbgSGf5PDTI-a0erA
6. z85              40  ]TTYq5lu#-orX&I7YCU#^rxh48?xf8<NyRy>cPDs
7. base58           44  HUJwvQW9oiVJAnipdRLK2jUexSUthwimGcPuvL5F6SpX
```

## 3. Ten SHA-1 digests, seven encodings each

Blobs actually present in the git repository holding the same binaries.

### 1

```
1. raw bytes        20  ......9Db)..XR...h.4
2. hex (current)    40  05efe8f2b4e039446229dbce5852f095a1681134
3. HEX upper        40  05EFE8F2B4E039446229DBCE5852F095A1681134
4. base32 RFC4648   32  AXX6R4VU4A4UIYRJ3PHFQUXQSWQWQEJU
5. base64url        27  Be_o8rTgOURiKdvOWFLwlaFoETQ
6. z85              25  1[gWCWbr@jvKZ6Ssw[TNP>C2{
7. base58           27  5oFanqoZWWNPmJJKVYtdxuMj3bh
```

### 2

```
1. raw bytes        20  ..k7.......v...D.7..
2. hex (current)    40  07956b371784c7cd8dd9da76f02e8644c237ceee
3. HEX upper        40  07956B371784C7CD8DD9DA76F02E8644C237CEEE
4. base32 RFC4648   32  A6KWWNYXQTD43DOZ3J3PALUGITBDPTXO
5. base64url        27  B5VrNxeEx82N2dp28C6GRMI3zu4
6. z85              25  2Bf6-7LG&NJOi3e[gGC-.z/^d
7. base58           27  78RDNA1qiBNMwyFtGjhr2QJWkrH
```

### 3

```
1. raw bytes        20  .....'z..%.U.....'y.
2. hex (current)    40  15ae86db1b277a8be125a055b40daffc98277994
3. HEX upper        40  15AE86DB1B277A8BE125A055B40DAFFC98277994
4. base32 RFC4648   32  CWXINWY3E55IXYJFUBK3IDNP7SMCO6MU
5. base64url        27  Fa6G2xsneovhJaBVtA2v_JgneZQ
6. z85              25  6%rqC8Z/@&&u+c%V<<kpM)Wfz
7. base58           27  JX99U4dftCHKJQxw2gdHSaXCbZM
```

### 4

```
1. raw bytes        20  )....>.G..N....Kd.r.
2. hex (current)    40  2999b31fad3e9747faa14edc82dae64b64ff7297
3. HEX upper        40  2999B31FAD3E9747FAA14EDC82DAE64B64FF7297
4. base32 RFC4648   32  FGM3GH5NH2LUP6VBJ3OIFWXGJNSP64UX
5. base64url        27  KZmzH60-l0f6oU7cgtrmS2T_cpc
6. z85              25  dvEH:TV&7w}K{WtG4/uWwDcXp
7. base58           27  acemHm1abtKfSqQAbaGiH1QFVxJ
```

### 5

```
1. raw bytes        20  -RSq?.2,.....t8.....
2. hex (current)    40  2d5253713fbe322cd8dba804007438daedb5f606
3. HEX upper        40  2D5253713FBE322CD8DBA804007438DAEDB5F606
4. base32 RFC4648   32  FVJFG4J7XYZCZWG3VACAA5BY3LW3L5QG
5. base64url        27  LVJTcT--MizY26gEAHQ42u219gY
6. z85              25  eMbI!kFw)7/Xrtc0cyiO)x#S(
7. base58           27  dd3rwfHRNNGy7zTPGwhdagxCmA5
```

### 6

```
1. raw bytes        20  @...VH..I%._..%.....
2. hex (current)    40  40b3e9b156488dc749251b5f89aa25d2b61515e3
3. HEX upper        40  40B3E9B156488DC749251B5F89AA25D2B61515E3
4. base32 RFC4648   32  ICZ6TMKWJCG4OSJFDNPYTKRF2K3BKFPD
5. base64url        27  QLPpsVZIjcdJJRtfiaol0rYVFeM
6. z85              25  k^PZWr.ej<nHkr.Ik?(IWIoLq
7. base58           27  uHNaJzmwf3vC2Juw6EUNn38ncGS
```

### 7

```
1. raw bytes        20  A........0a\.'......
2. hex (current)    40  41a60a96191a0a2e9830615c0227a598ebcd1ccf
3. HEX upper        40  41A60A96191A0A2E9830615C0227A598EBCD1CCF
4. base32 RFC4648   32  IGTAVFQZDIFC5GBQMFOAEJ5FTDV42HGP
5. base64url        27  QaYKlhkaCi6YMGFcAielmOvNHM8
6. z85              25  l8C0P85-&mM[R@N0W<?i(=*A}
7. base58           27  v3hXLhaKHAcrk66awUyLNN7eQ7p
```

### 8

```
1. raw bytes        20  j{y6xO87...{.e....L.
2. hex (current)    40  6a7b7936784f383700d6f97bd86588b5a9884cfc
3. HEX upper        40  6A7B7936784F383700D6F97BD86588B5A9884CFC
4. base32 RFC4648   32  NJ5XSNTYJ44DOAGW7F55QZMIWWUYQTH4
5. base64url        27  ant5NnhPODcA1vl72GWItamITPw
6. z85              25  yi$j:CUZpT0m{%)/KY(DSFBmC
7. base58           28  2V3RJ61JKyYfWKquiErR6BiyQ3TR
```

### 9

```
1. raw bytes        20  q.6.2."Sc..?."./.NU.
2. hex (current)    40  71a536d232d32253639b163f0122d52f944e55e0
3. HEX upper        40  71A536D232D32253639B163F0122D52F944E55E0
4. base32 RFC4648   32  OGSTNURS2MRFGY43CY7QCIWVF6KE4VPA
5. base64url        27  caU20jLTIlNjmxY_ASLVL5ROVeA
6. z85              25  AIUOwgsEBCw1ak#0v35ELULlp
7. base58           28  2aq8AmqD3ydDpxRstGfRE6Dw6xto
```

### 10

```
1. raw bytes        20  w.1!...qK..{G9..#.w.
2. hex (current)    40  77e93121bf8c19714b19097b4739b206230677cb
3. HEX upper        40  77E93121BF8C19714B19097B4739B206230677CB
4. base32 RFC4648   32  O7UTCIN7RQMXCSYZBF5UOONSAYRQM56L
5. base64url        27  d-kxIb-MGXFLGQl7RzmyBiMGd8s
6. z85              25  CJ*?9ZL<4IobO4.m(^<Vbl&wn
7. base58           28  2ftmPoTSG4fTay3s5w7yCLSqbkGi
```

## 4. Effect on a real manifest

The git node: 169 records, 27 distinct digests, one of which is
referenced by 140 records. Digest bytes only; the rest of the record is
excluded.

| Encoding | per record | 169 records | vs today |
|---|---|---|---|
| 1. raw bytes | 32 B | 5408 B | 2.09x |
| 2. hex (current) | 67 B | 11323 B | 1.00x |
| 3. HEX upper | 64 B | 10816 B | 1.05x |
| 4. base32 RFC4648 | 52 B | 8788 B | 1.29x |
| 5. base64url | 43 B | 7267 B | 1.56x |
| 6. z85 | 40 B | 6760 B | 1.68x |
| 7. base58 | 44 B | 7436 B | 1.52x |
| **interned, u8 index** | **1 B** | **1033 B** | **11.0x** |
| **interned, u16 index** | **2 B** | **1202 B** | **9.4x** |

Interning wins because it is the only row that exploits the 140-fold
repetition. No encoding can, however dense.

## 5. Truncation, and what it costs

A digest may be shortened if the collision probability over the object
count is acceptable. Birthday bound, n objects into 2^b:  p = n^2 / 2^(b+1)

| Kept | Bits | p at n=1,157 | p at n=10^6 | p at n=10^9 |
|---|---|---|---|---|
| 4 B | 32 | 2e-04 | 1e+02 | 1e+08 |
| 6 B | 48 | 2e-09 | 2e-03 | 2e+03 |
| 8 B | 64 | 4e-14 | 3e-08 | 3e-02 |
| 12 B | 96 | 8e-24 | 6e-18 | 6e-12 |
| 16 B | 128 | 2e-33 | 1e-27 | 1e-21 |
| 32 B | 256 | 6e-72 | 4e-66 | 4e-60 |

At 8 bytes the probability of any collision among a billion objects is
around 5e-2, which is too high for a store that must never confuse two
programs. At 16 bytes it is negligible at every scale shown. Note that
truncation and interning compose: 27 distinct 16-byte digests plus 169
one-byte indices is 601 bytes, 18.8x smaller than today.

## 6. Recommendation

Intern, and store raw. The encoding question is secondary to the
repetition question, and interning removes the repetition entirely.
Raw is then the obvious choice because nothing reads a manifest by eye.
If a printable form is ever needed for display, z85 at 40 characters is
the densest, and base58 at 44 is the one a person could read aloud.
