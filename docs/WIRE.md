# kati value wire format v1

The `.pbr` header is followed by a payload. This document freezes the first
payload framing used by the Zig core.

Each field is encoded as:

```text
FIELD_ID   varint
WIRE_TYPE  u8
VALUE      wire-type dependent
```

Wire types:

| Value | Type | Encoding |
|---|---:|---|
| unsigned integer / bool | 0 | LEB128 varint |
| signed integer | 0 | ZigZag + LEB128 |
| fixed64 / f64 | 1 | 8-byte little-endian |
| string / bytes / nested payload | 2 | length varint + bytes |
| fixed32 / f32 | 5 | 4-byte little-endian |

Field IDs are positive. Unknown fields can be skipped using their wire type.
The core rejects malformed/truncated values rather than silently recovering.

This document is the payload codec. The schema language is `LANGUAGE.md`.
Arrays, maps and nested structs are length-delimited: a count varint, then
bare items. Mux frames sit beside the payload and do not change the `.pbr`
header:

```text
CHID   u16 LE
FLAGS  u8     FIN SYN RST ACK COMPRESSED
SEQ    u32 LE
LEN    varint
DATA   n B
```


## Sections (FLAGS bit 5)

Zig core only (the C core, C++ header and Rust crate do not read it yet).

`HEADER` as above, zero-padded to the next 64-byte boundary. `PAYLOAD` is
`SECTION_COUNT u32` followed by one 40-byte entry per section
(`kind u32, record_size u32, offset u64, size u64, count u64, align u32, crc32c u32`,
little endian) and the raw payloads, each aligned to `align` (power of two, at most 64).
`offset` counts from the start of the file. `record_size = 0` marks a blob with
`count = 1`. Compressed, encrypted and big-endian documents are rejected.
`sectionsValidate` must succeed before any span is used.
