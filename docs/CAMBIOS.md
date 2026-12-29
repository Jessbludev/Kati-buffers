# Registro de cambio

Fecha: 2026-12-28. Este archivo no enmienda el wire. Si discrepa de `WIRE.md`, `FORMAT.md` o `LANGUAGE.md`, manda el código.

## Dónde está el árbol

| | |
| --- | --- |
| Rama | `v0.7-engine` |
| Local | `c2f779d` — *Close P0 schema identity and record checks.* |
| Origin | `798a4ab` — *kati v0.7.0: Zig 0.16 engine/core*. El commit local no está subido |
| Librería | `0.7.0` (`zig/VERSION`, `build.zig.zon`) |
| Compilador | Zig **0.16.0**. `minimum_zig_version = "0.16.0"`. La migración a **0.17.1** no está hecha |

## Cerrado en `c2f779d`

El hash de schema incluye un byte de kind después del nombre: `config` 1, `struct` 2, `buffer` 3, `union` 4, `enum` 5. Dos raíces con los mismos campos y distinto kind ya no colisionan. El fixture `@strict config AppConfig` vale `0xffe1bc779cb8c0de`. El valor anterior, sin ese byte, era `0x3d742323fdeca80b`. El algoritmo sigue siendo FNV-1a provisional, prefijo `kati-schema-v1\0`. `@max`, `@default` y los permisos no entran.

Los enteros de la forma pretty pasan por el parser que rechaza desbordamiento. El lexer C acepta literales hex, octal y binario en anotaciones. Un payload `union` es exactamente un brazo conocido. Los discriminantes `enum` van de 1 a 128; el core Zig rechaza 0, duplicados y valores que no son variante. C y Rust siguen saltándose el cuerpo de un `enum`.

Archivos: `zig/src/schema.zig`, `zig/src/pretty.zig`, `zig/src/record.zig`, `zig/tests/schema_test.zig`, `zig/tests/pretty_test.zig`, `c/include/kati.h`, `c/src/kati.c`, `c/tests/test.c`, `rust/src/lib.rs`, `cpp/examples/hash.cpp`, `README.md`, `docs/DESIGN.md`, `docs/FORMAT.md`, `docs/LANGUAGE.md`, `zig/docs/DESIGN.md`, `zig/docs/FORMAT.md`.

El wire no cambió: magic `PBR\x01`, flags, hash de 8 bytes, longitud en LEB128, campos TLV.

## Fuera de este commit

No está en el repositorio y no es parte del formato.

- Banco de audio. Guía en `artifacts/features/banco-audio.md`. El TLV no tiene arrays de ancho fijo ni alineación de sección. No se parchea `PBR\x01` para obtenerlas.
- Vectores M0 del banco, magic `KAB\x01`, en `artifacts/features/banco-m0/`. No son `.pbr`. El generador es `pack.py`. Los cinco válidos y su BLAKE3:

| archivo | bytes | blake3 |
| --- | ---: | --- |
| `valid/min.kab` | 464 | `211c3634d6ed8ee7623f3adfd629a0b91150ad208226c829ee52658fada3c495` |
| `valid/events-1000.kab` | 24440 | `d3f585a372005f078bba6984eccb51b9b3d1c39e02bfec78a5bbee1032fdf060` |
| `valid/nodes-1000.kab` | 4368 | `b41b09fdf9cc53443941d22cd4a060269c57ed96146d110cbf281c582325ba2f` |
| `valid/pcm.kab` | 480 | `aef6d172e0eff0790ce158f163bdf23c3a1c1c6d5c3f93d1d89fc15eff2e543e` |
| `valid/unknown.kab` | 508 | `b5ea762af49adeb6e1456bdb606033a7219d86f2b172ade96df1aab1c7325b51` |

Los rechazos están en `MANIFEST.txt` de esa carpeta. HMF quedó como discusión y no tiene dossier en este árbol.

## Siguiente: Zig 0.17.1, sin empezar

0.17.1 (3 de noviembre de 2026) es corrección de 0.17.0. El corte que importa es 0.16 → 0.17. El wire, el hash y los guests C y Rust no entran en ese paso.

Sitios del árbol 0.16 que ese compilador rompe, leídos aquí, no de memoria de otro proyecto:

| Sitio | Qué hay ahora |
| --- | --- |
| `zig/build.zig:36` | `if (b.args) \|args\| run_cmd.addArgs(args);` |
| `zig/src/wal.zig:64`, `schema.zig:522`, `record.zig:143`, `record.zig:184` | repetición `[_]T{x} ** N` |
| `zig/src/schema.zig`, `value.zig:29`, `block.zig:37` | `@intFromEnum` |
| `zig/tests/schema_test.zig:75` | `std.fmt.bufPrint` |
| `zig/src/main.zig` | `std.process.Init` y `std.process.Args.Iterator` |
| `zig/build.zig.zon`, `README.md`, `zig/README.md`, `zig/src/kati.zig` | el texto dice 0.16.0 |

No se afirma el reemplazo de cada llamada hasta que 0.17.1 compile este árbol. `minimum_zig_version` cambia solo cuando `zig build test` y `zig build freestanding` pasan.
