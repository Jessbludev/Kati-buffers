# kati — initial Zig architecture

## Principle

`kati` is split into two layers:

- `src/kati.zig`: protocol core. No allocator, OS API, thread, global mutable state, GC or managed runtime dependency.
- `src/main.zig`: optional host CLI. It may use Zig standard library and OS facilities.

The protocol header follows the supplied specification: `PBR\x01`, flags, 64-bit schema hash, and LEB128 payload length.

## Compatibility rule

The byte format is part of the public contract. Changes to field encoding, header layout, endianness or varint semantics require a format-version decision.

## Safety policy

- Bounds checked reads/writes.
- Malformed input returns errors; no partial success.
- Varints reject overflow and overlong encodings.
- Reserved header bits are rejected.
- No implicit allocation in the protocol core.
- No hidden mutation.

## What 0.7 contains

The core compiles with Zig 0.17.1. That move did not change the bytes.

Present: header codec, checked LEB128, schema parser, field ids, provisional FNV-1a hash, value codec, pretty assembler and disassembler, nested named types, dotted paths, rwx, record builder, WAL overlays, 64 KiB `none` blocks with CRC32C, mux frames, and the CLI (`inspect`, `assemble`, `disasm`, `check`, `get`, `dump`). C is the ABI. C++ and Rust bind the same bytes. C and Rust skip an `enum` body.

Not in this tree: a Kotlin adapter, a TypeScript host, and the audio-bank section mode. None of those are part of `PBR\x01`.

## Schema compiler boundary

`src/schema.zig` is intentionally separate from the protocol core. It parses the textual `.pbr` schema into fixed-capacity structures supplied by the caller and performs no allocation.

The grammar supports `@strict`, `config`/`struct`/`buffer`/`union`/`enum`, primitive fields, `[T]` and `array[T]`, `map<K,V>` and `map[K,V]`, and the annotations `@required`, `@max(n)`, `@id(n)`, `@compress(name)`, defaults and permissions.

Field IDs are explicit with `@id(n)` or deterministic 1-based declaration order. Duplicate IDs and names are rejected. In the Zig core, enum variant values use that same id space (1 through 128); 0, duplicates and values above 128 are rejected. The C and Rust schema parsers skip an `enum` body and do not apply that check. A `union` payload is exactly one known arm, enforced by the Zig assembler, the walker and `Builder`. The schema hash is FNV-1a over a canonical transcript that includes the kind byte, and is provisional until v1 format freeze. AppConfig is `0xffe1bc779cb8c0de`.
