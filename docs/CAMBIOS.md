# Registro de cambio

Fecha: 2026-12-28. Este archivo no enmienda el wire. Si discrepa de `WIRE.md`, `FORMAT.md` o `LANGUAGE.md`, manda el código.

## Dónde está el árbol

| | |
| --- | --- |
| Rama | `v0.7-engine` |
| Local | `522bdfc` y, encima, esta migración. Origin no la tiene |
| Origin | `798a4ab` — *kati v0.7.0: Zig 0.16 engine/core* |
| Librería | `0.7.0` (`zig/VERSION`, `build.zig.zon`). No cambia con el compilador |
| Compilador | Zig **0.17.1**. `minimum_zig_version = "0.17.1"` |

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

## Hecho: Zig 0.17.1

0.17.1 es la corrección de 0.17.0 (3 de noviembre de 2026). El corte aplicado es 0.16.0 → 0.17.1. `zig build test` pasó, y ese paso ya depende de `freestanding`. El hash de `AppConfig` sigue siendo `0xffe1bc779cb8c0de`. El wire no cambió. C y Rust no se tocaron. `zig/src/main.zig` tampoco: `std.process.Init` y `std.process.Args.Iterator` siguen en la biblioteca estándar.

| Sitio | 0.16 | 0.17.1 |
| --- | --- | --- |
| `zig/build.zig` | `if (b.args) \|args\| run_cmd.addArgs(args)` | `run_cmd.addPassthruArgs()`. `b.args` ya no existe. Los argumentos de `zig build run --` se reenvían en la fase make |
| `wal.zig`, `schema.zig`, `record.zig` | `[_]T{x} ** N` | `@splat`. La repetición de arrays se eliminó |
| `schema.zig`, `value.zig`, `block.zig` | `@intFromEnum` | `@backingInt`. Estaba en desuso. `Primitive` no declara entero de respaldo; el builtin igual compiló y los tests del hash no se movieron |
| `tests/schema_test.zig` | `std.fmt.bufPrint` | `std.mem.print`. `bufPrint` sigue existiendo como alias en desuso |
| `build.zig.zon`, `README.md`, `zig/README.md`, `kati.zig`, `io.zig` | el texto decía 0.16 | dicen 0.17.1, salvo `io.zig`, que ya no ata la regla del nombre `byte` a una versión |

`zig build -Doptimize=ReleaseFast` todavía compila: `ReleaseFast` es un alias en desuso que la biblioteca marca para quitar después de 0.18.0. La ayuda del proyecto solo lista `debug`, `safe`, `fast` y `small`. El comando documentado queda `zig build -Doptimize=fast`.

## Documentación alineada al árbol

Tres frases ya no decían lo que el código hace.

- `zig/docs/WIRE.md` decía que arrays y maps llegarían en el siguiente incremento. El codec ya los escribe: longitud, conteo en LEB128, elementos desnudos. La copia queda igual que `docs/WIRE.md`, mux incluido.
- `DESIGN.md` listaba el parser, el hash, pretty, los bloques y el ABI como trabajo siguiente. Eso es 0.7. Kotlin, TypeScript y el modo sección del banco de audio no están en el árbol y no son `PBR\x01`.
- `LANGUAGE.md` atribuía las dos grafías de `array` y `map` a un host TypeScript. Las aceptan el core Zig, el ABI C y el guest Rust. No hay host TypeScript.
