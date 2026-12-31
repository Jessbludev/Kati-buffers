//! Secciones v2 del payload .pbr: directorio + secciones crudas tipadas.
//!
//! El core sigue siendo agnóstico del dominio: transporta, alinea, checksuma y
//! valida una sección, pero nunca dice qué significa una sección.
//!
//!   HEADER  MAGIC | FLAGS (bit 5 = has-sections) | SCHEMA_HASH u64 | PAYLOAD_LEN varint
//!           | relleno cero hasta el siguiente limite de 64 bytes
//!   PAYLOAD SECTION_COUNT u32
//!           | SECTION_COUNT entradas de directorio (40 bytes cada una)
//!           | payloads crudos, cada uno alineado a su ALIGN
//!
//! Entrada del directorio (little endian):
//!   KIND        u32   etiqueta opaca, propiedad del escritor
//!   RECORD_SIZE u32   0 = blob opaco; >0 = array de registros de ancho fijo
//!   OFFSET      u64   offset absoluto del payload, desde el inicio del fichero
//!   SIZE        u64   tamaño del payload en bytes
//!   COUNT       u64   número de registros (1 si es blob)
//!   ALIGN       u32   alineación exigida (potencia de dos, <= 64)
//!   CRC32C      u32   CRC32C del payload de la sección
//!
//! Reglas:
//!   - Ancho fijo: COUNT * RECORD_SIZE == SIZE. Sin tag por elemento, sin varint.
//!   - Alineación: el payload arranca en un límite de 64 bytes y cada sección en el suyo.
//!   - Zero copy: el lector devuelve spans dentro del buffer del caller.
//!   - KIND desconocido: se salta (o error en modo estricto).
//!   - La validación es fail-closed y de una pasada: cada caso tiene su código.
//!
//! Freestanding: sin allocator, sin OS, sin threads. El llamante posee los buffers.

const std = @import("std");
const io = @import("io.zig");
const crc = @import("crc.zig");

pub const Error = io.Error || error{
    SectionOutOfRange,
    SectionOverlap,
    SectionCountMismatch,
    SectionAlignment,
    SectionCrcMismatch,
    SectionKindUnknown,
    SectionBadDir,
    SectionTooMany,
};

pub const MAGIC = "PBR\x01";
pub const FLAG_HAS_SECTIONS: u8 = 0x20;
pub const MAX_SECTIONS = 64;
pub const DIR_SIZE = 40;
pub const ALIGN_MAX = 64;

pub const Section = struct {
    kind: u32 = 0,
    record_size: u32 = 0,
    offset: u64 = 0,
    size: u64 = 0,
    count: u64 = 0,
    /// 'align' es palabra reservada en Zig; el byte es el mismo (offset 32).
    alignment: u32 = 0,
    crc32c: u32 = 0,
};

pub const Dir = struct {
    items: [MAX_SECTIONS]Section = undefined,
    count: usize = 0,
    payload_len: u64 = 0,
    payload_offset: usize = 0,
};

pub const DocSection = struct {
    kind: u32,
    record_size: u32,
    count: u64,
    alignment: u32,
    data: []const u8,
    size: u64,
};

/// Documento en construccion: el llamante conserva los payloads.
pub const Doc = struct {
    sections: [MAX_SECTIONS]DocSection = undefined,
    count: usize = 0,

    pub fn init() Doc {
        return .{};
    }

    /// Anade una seccion. No copia: el llamante mantiene el buffer vivo.
    pub fn add(self: *Doc, kind: u32, record_size: u32, count: u64, alignment: u32, data: []const u8, size: u64) Error!void {
        if (self.count >= MAX_SECTIONS) return error.SectionTooMany;
        if (data.len != size) return error.SectionCountMismatch;
        if (record_size > 0) {
            const want = std.math.mul(u64, count, record_size) catch return error.SectionCountMismatch;
            if (want != size) return error.SectionCountMismatch;
        } else if (count != 1) return error.SectionCountMismatch;
        if (alignment == 0 or (alignment & (alignment - 1)) != 0 or alignment > ALIGN_MAX) return error.SectionAlignment;
        self.sections[self.count] = .{
            .kind = kind,
            .record_size = record_size,
            .count = count,
            .alignment = alignment,
            .data = data,
            .size = size,
        };
        self.count += 1;
    }

    /// Escribe el documento v2 completo. Devuelve los bytes escritos.
    pub fn write(self: *const Doc, out: []u8, flags: u8, schema_hash: u64) Error!usize {
        var rel: u64 = 4 + @as(u64, DIR_SIZE) * @as(u64, @intCast(self.count));
        var offs: [MAX_SECTIONS]u64 = undefined;
        for (self.sections[0..self.count], 0..) |s, i| {
            rel = alignUp(rel, s.alignment);
            offs[i] = rel;
            rel += s.size;
        }
        const payload_len = rel;
        const header_len = alignUp(13 + io.lebSize(payload_len), ALIGN_MAX);

        var w = io.Writer.init(out);
        try w.bytes(MAGIC);
        try w.byte(flags | FLAG_HAS_SECTIONS);
        try w.u64le(schema_hash);
        try w.varint(payload_len);
        while (w.pos < header_len) try w.byte(0);
        try w.u32le(@intCast(self.count));
        for (self.sections[0..self.count], 0..) |s, i| {
            try w.u32le(s.kind);
            try w.u32le(s.record_size);
            try w.u64le(header_len + offs[i]);
            try w.u64le(s.size);
            try w.u64le(s.count);
            try w.u32le(s.alignment);
            try w.u32le(crc.crc32c(s.data[0..@intCast(s.size)]));
        }
        var cur: u64 = 4 + @as(u64, DIR_SIZE) * @as(u64, @intCast(self.count));
        for (self.sections[0..self.count], 0..) |s, i| {
            while (cur < offs[i]) {
                try w.byte(0);
                cur += 1;
            }
            try w.bytes(s.data[0..@intCast(s.size)]);
            cur += s.size;
        }
        return w.pos;
    }
};

/// Lee el directorio de secciones del payload (sin la cabecera).
pub fn readDirectory(payload: []const u8) Error!Dir {
    var dir = Dir{};
    if (payload.len < 4) return error.Truncated;
    var r = io.Reader.init(payload);
    const count = try r.u32le();
    if (count > MAX_SECTIONS) return error.SectionTooMany;
    if (@as(u64, count) * DIR_SIZE + 4 > payload.len) return error.SectionBadDir;
    for (0..count) |i| {
        var s = Section{};
        s.kind = try r.u32le();
        s.record_size = try r.u32le();
        s.offset = try r.u64le();
        s.size = try r.u64le();
        s.count = try r.u64le();
        s.alignment = try r.u32le();
        s.crc32c = try r.u32le();
        dir.items[i] = s;
    }
    dir.count = count;
    return dir;
}

/// Valida el documento: una pasada, fail-closed, un codigo por caso.
/// La entrada no es confiable: toda la aritmetica comprueba desbordamiento.
pub fn validate(data: []const u8, dir: Dir, known_kinds: []const u32, strict: bool) Error!void {
    const base: u64 = dir.payload_offset;
    if (base > data.len or dir.payload_len > data.len - base) return error.SectionOutOfRange;
    const limit = base + dir.payload_len;
    // Ninguna seccion puede pisar el directorio.
    const first = base + 4 + @as(u64, DIR_SIZE) * dir.count;
    var i: usize = 0;
    while (i < dir.count) : (i += 1) {
        const s = dir.items[i];
        if (s.offset < first or s.offset > limit or s.size > limit - s.offset) return error.SectionOutOfRange;
        const end = s.offset + s.size;
        if (s.alignment == 0 or (s.alignment & (s.alignment - 1)) != 0 or s.alignment > ALIGN_MAX) return error.SectionAlignment;
        if (s.offset % s.alignment != 0) return error.SectionAlignment;
        if (s.record_size > 0) {
            const want = std.math.mul(u64, s.count, s.record_size) catch return error.SectionCountMismatch;
            if (want != s.size) return error.SectionCountMismatch;
        } else if (s.count != 1) {
            return error.SectionCountMismatch;
        }
        if (crc.crc32c(data[@intCast(s.offset)..@intCast(end)]) != s.crc32c) return error.SectionCrcMismatch;
        // solape: dos secciones no pueden pisarse
        var j: usize = 0;
        while (j < i) : (j += 1) {
            const o = dir.items[j];
            const o_end = o.offset + o.size;
            if (s.offset < o_end and o.offset < end) return error.SectionOverlap;
        }
        if (strict and known_kinds.len > 0) {
            var known = false;
            for (known_kinds) |k| {
                if (k == s.kind) {
                    known = true;
                    break;
                }
            }
            if (!known) return error.SectionKindUnknown;
        }
    }
}

/// Span de una seccion: puntero dentro del buffer del caller (zero copy).
pub const Span = struct {
    data: []const u8,
    count: u64,
    record_size: u32,
};

pub fn span(data: []const u8, dir: Dir, kind: u32) ?Span {
    for (dir.items[0..dir.count]) |s| {
        if (s.kind != kind) continue;
        if (s.offset > data.len or s.size > data.len - s.offset) return null;
        return .{
            .data = data[@intCast(s.offset)..@intCast(s.offset + s.size)],
            .count = s.count,
            .record_size = s.record_size,
        };
    }
    return null;
}

fn alignUp(value: u64, alignment: u64) u64 {
    return (value + alignment - 1) & ~(alignment - 1);
}

test "el documento v2 alinea el payload a 64 bytes" {
    var doc = Doc.init();
    const data = [_]u8{ 1, 2, 3, 4 };
    try doc.add(7, 4, 1, 4, &data, data.len);
    var out: [512]u8 = undefined;
    const n = try doc.write(&out, 0, 0);
    try std.testing.expectEqual(@as(u8, FLAG_HAS_SECTIONS), out[4]);
    // el relleno hasta 64 bytes es cero (el varint de payload_len ocupa 1 byte: 48)
    try std.testing.expectEqual(@as(u8, 48), out[13]);
    var i: usize = 14;
    while (i < 64) : (i += 1) try std.testing.expectEqual(@as(u8, 0), out[i]);
    // el directorio empieza en 64: SECTION_COUNT = 1
    try std.testing.expectEqual(@as(u32, 1), @as(u32, out[64]) | (@as(u32, out[65]) << 8) | (@as(u32, out[66]) << 16) | (@as(u32, out[67]) << 24));
    try std.testing.expect(n > 64);
}

test "el directorio se lee y el span es zero copy" {
    var doc = Doc.init();
    const data = [_]u8{ 1, 2, 3, 4, 5, 6, 7, 8 };
    try doc.add(9, 4, 2, 8, &data, data.len);
    var out: [512]u8 = undefined;
    _ = try doc.write(&out, 0, 0);
    const payload = out[64..];
    const dir = try readDirectory(payload);
    try std.testing.expectEqual(@as(usize, 1), dir.count);
    const sp = span(out[0..], dir, 9) orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(@as(u64, 2), sp.count);
    try std.testing.expectEqual(@as(usize, 8), sp.data.len);
}

