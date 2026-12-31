//! Tests del core de secciones v2.

const std = @import("std");
const kati = @import("kati");

const Meta = extern struct {
    schema_version: u32,
    sample_rate: u32,
    seed: u64,
    loop_start: i64,
    loop_end: i64,
    node_count: u32,
    flags: u32,
};

const GraphNode = extern struct {
    id: u32,
    kind: u32,
    input: u32,
    _pad: u32,
    freq: f32,
    cutoff: f32,
    q: f32,
    gain: f32,
};

const Event = extern struct {
    frame: i64,
    node: u32,
    param: u32,
    value: f32,
    kind: u32,
};

const Breakpoint = extern struct {
    frame: i64,
    value: f32,
    interp: u32,
};

const DecisionRow = extern struct {
    next: u32,
    weight_cum: u32,
    payload: u32,
};

const SampleRef = extern struct {
    sample_id: u32,
    flags: u32,
    offset: u64,
    length: u32,
    _pad: u32,
};

const NONE: u32 = 0xffff_ffff;

test "el directorio se lee, se valida y el span es zero copy" {
    const meta = Meta{ .schema_version = 0, .sample_rate = 48000, .seed = 1, .loop_start = 0, .loop_end = 0, .node_count = 0, .flags = 0 };
    const metas = [_]Meta{meta};
    const events = [_]Event{.{ .frame = 0, .node = 0, .param = 0, .value = 1, .kind = 0 }};
    var doc = kati.section.Doc.init();
    try doc.add(1, @sizeOf(Meta), 1, @alignOf(Meta), std.mem.sliceAsBytes(&metas), @sizeOf(Meta));
    try doc.add(3, @sizeOf(Event), events.len, @alignOf(Event), std.mem.sliceAsBytes(&events), @sizeOf(Event) * events.len);

    var out: [2048]u8 = undefined;
    const n = try doc.write(&out, 0, 0);

    const dir = try kati.sectionsRead(out[0..n]);
    try std.testing.expectEqual(@as(usize, 2), dir.count);
    try kati.sectionsValidate(out[0..n], dir, &.{ 1, 3 }, true);

    const sp = kati.sectionSpan(out[0..n], dir, 3) orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(@as(u64, 1), sp.count);
    try std.testing.expectEqual(@as(usize, @sizeOf(Event)), sp.data.len);
}

test "un CRC corrupto se rechaza" {
    const meta = Meta{ .schema_version = 0, .sample_rate = 48000, .seed = 1, .loop_start = 0, .loop_end = 0, .node_count = 0, .flags = 0 };
    const metas = [_]Meta{meta};
    var doc = kati.section.Doc.init();
    try doc.add(1, @sizeOf(Meta), 1, @alignOf(Meta), std.mem.sliceAsBytes(&metas), @sizeOf(Meta));
    var out: [2048]u8 = undefined;
    const n = try doc.write(&out, 0, 0);
    out[n - 1] ^= 0xff;
    const dir = try kati.sectionsRead(out[0..n]);
    try std.testing.expectError(error.SectionCrcMismatch, kati.sectionsValidate(out[0..n], dir, &.{1}, true));
}

test "un kind desconocido en modo estricto se rechaza y en modo permisivo se salta" {
    const meta = Meta{ .schema_version = 0, .sample_rate = 48000, .seed = 99, .loop_start = 0, .loop_end = 0, .node_count = 0, .flags = 0 };
    const metas = [_]Meta{meta};
    var doc = kati.section.Doc.init();
    try doc.add(99, @sizeOf(Meta), 1, @alignOf(Meta), std.mem.sliceAsBytes(&metas), @sizeOf(Meta));
    var out: [2048]u8 = undefined;
    const n = try doc.write(&out, 0, 0);
    const dir = try kati.sectionsRead(out[0..n]);
    try std.testing.expectError(error.SectionKindUnknown, kati.sectionsValidate(out[0..n], dir, &.{1}, true));
    try kati.sectionsValidate(out[0..n], dir, &.{1}, false);
}

test "el core Zig produce el mismo binario que el motor (golden M0)" {
    const metas = [_]Meta{.{ .schema_version = 0, .sample_rate = 48000, .seed = 0xfeed_face, .loop_start = 0, .loop_end = 48000, .node_count = 2, .flags = 0 }};
    const graph = [_]GraphNode{
        .{ .id = 0, .kind = 0, .input = NONE, ._pad = 0, .freq = 440, .cutoff = 1000, .q = 0.707, .gain = 1 },
        .{ .id = 1, .kind = 2, .input = 0, ._pad = 0, .freq = 0, .cutoff = 0, .q = 0, .gain = 0.5 },
    };
    const events = [_]Event{
        .{ .frame = 0, .node = 0, .param = 1, .value = 440, .kind = 0 },
        .{ .frame = 24000, .node = 1, .param = 0, .value = 1, .kind = 0 },
    };
    const automation = [_]Breakpoint{
        .{ .frame = 0, .value = 0, .interp = 1 },
        .{ .frame = 24000, .value = 1, .interp = 1 },
    };
    const decision = [_]DecisionRow{
        .{ .next = 1, .weight_cum = 10, .payload = 0 },
        .{ .next = 0, .weight_cum = 20, .payload = 1 },
    };
    const refs = [_]SampleRef{
        .{ .sample_id = 7, .flags = 0, .offset = 4096, .length = 48000, ._pad = 0 },
    };

    var doc = kati.section.Doc.init();
    try doc.add(1, @sizeOf(Meta), 1, @alignOf(Meta), std.mem.sliceAsBytes(&metas), @sizeOf(Meta));
    try doc.add(2, @sizeOf(GraphNode), graph.len, @alignOf(GraphNode), std.mem.sliceAsBytes(&graph), @sizeOf(GraphNode) * graph.len);
    try doc.add(3, @sizeOf(Event), events.len, @alignOf(Event), std.mem.sliceAsBytes(&events), @sizeOf(Event) * events.len);
    try doc.add(4, @sizeOf(Breakpoint), automation.len, @alignOf(Breakpoint), std.mem.sliceAsBytes(&automation), @sizeOf(Breakpoint) * automation.len);
    try doc.add(5, @sizeOf(DecisionRow), decision.len, @alignOf(DecisionRow), std.mem.sliceAsBytes(&decision), @sizeOf(DecisionRow) * decision.len);
    try doc.add(6, @sizeOf(SampleRef), refs.len, @alignOf(SampleRef), std.mem.sliceAsBytes(&refs), @sizeOf(SampleRef) * refs.len);

    var out: [4096]u8 = undefined;
    const n = try doc.write(&out, 0, 0);
    // el golden del motor (fx/bank-v0.pbr) con sus seis secciones
    try std.testing.expectEqual(@as(usize, 544), n);
    try std.testing.expectEqual(@as(u32, 0xf509217e), kati.crc.crc32c(out[0..n]));

    // comparacion byte a byte con el golden embebido (el binario que genera el
    // motor con su escritor temporal: las tres implementaciones coinciden)
    const golden_hex =
        "50425201200000000000000000e00300000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000060000000100000028000000380100000000000028000000000000000100000000000000080000001d737b3502000000200000006001000000000000400000000000000002000000000000000400000088a8e8780300000018000000a0010000000000003000000000000000020000000000000008000000af98da6a0400000010000000d0010000000000002000000000000000020000000000000008000000dceec651050000000c000000f0010000000000001800000000000000020000000000000004000000622bee97060000001800000008020000000000001800000000000000010000000000000008000000e1b5e15f000000000000000080bb0000cefaedfe00000000000000000000000080bb00000000000002000000000000000000000000000000ffffffff000000000000dc4300007a44f4fd343f0000803f010000000200000000000000000000000000000000000000000000000000003f000000000000000000000000010000000000dc4300000000c05d00000000000001000000000000000000803f0000000000000000000000000000000001000000c05d0000000000000000803f01000000010000000a000000000000000000000014000000010000000700000000000000001000000000000080bb000000000000";
    var golden: [544]u8 = undefined;
    {
        var gi: usize = 0;
        var k: usize = 0;
        while (k + 1 < golden_hex.len) : (k += 2) {
            golden[gi] = (hexVal(golden_hex[k]) << 4) | hexVal(golden_hex[k + 1]);
            gi += 1;
        }
        try std.testing.expectEqual(@as(usize, 544), gi);
    }
    for (out[0..n], golden[0..]) |a, b| {
        try std.testing.expectEqual(a, b);
    }

    // y releido con el propio core, sin CRC ni errores
    const dir = try kati.sectionsRead(out[0..n]);
    try kati.sectionsValidate(out[0..n], dir, &.{ 1, 2, 3, 4, 5, 6 }, true);
    const sp = kati.sectionSpan(out[0..n], dir, 3) orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(@as(u64, 2), sp.count);
}

fn hexVal(c: u8) u8 {
    return switch (c) {
        '0'...'9' => c - '0',
        'a'...'f' => c - 'a' + 10,
        else => 0,
    };
}

fn oneSection(out: []u8) !usize {
    const payload = [_]u8{ 1, 2, 3, 4, 5, 6, 7, 8 };
    var doc = kati.section.Doc.init();
    try doc.add(1, 4, 2, 8, &payload, payload.len);
    return doc.write(out, 0, 0);
}

test "offset, size y count hostiles se rechazan sin desbordar" {
    var out: [256]u8 = undefined;
    const n = try oneSection(&out);
    const good = try kati.sectionsRead(out[0..n]);
    try kati.sectionsValidate(out[0..n], good, &.{1}, true);
    const max = std.math.maxInt(u64);
    var d = good;
    d.items[0].offset = max - 3;
    try std.testing.expectError(error.SectionOutOfRange, kati.sectionsValidate(out[0..n], d, &.{}, false));
    d = good;
    d.items[0].size = max;
    try std.testing.expectError(error.SectionOutOfRange, kati.sectionsValidate(out[0..n], d, &.{}, false));
    d = good;
    d.items[0].count = max;
    try std.testing.expectError(error.SectionCountMismatch, kati.sectionsValidate(out[0..n], d, &.{}, false));
    d = good;
    d.items[0].offset = d.payload_offset; // encima del directorio
    try std.testing.expectError(error.SectionOutOfRange, kati.sectionsValidate(out[0..n], d, &.{}, false));
}

test "ningun byte mutado ni truncado rompe el lector" {
    var out: [256]u8 = undefined;
    const n = try oneSection(&out);
    var prng = std.Random.DefaultPrng.init(1);
    const rnd = prng.random();
    for (0..20_000) |_| {
        var bad = out;
        for (0..1 + rnd.uintLessThan(usize, 8)) |_| bad[rnd.uintLessThan(usize, n)] = rnd.int(u8);
        const len = if (rnd.boolean()) n else rnd.uintLessThan(usize, n);
        const dir = kati.sectionsRead(bad[0..len]) catch continue;
        kati.sectionsValidate(bad[0..len], dir, &.{}, false) catch continue;
        _ = kati.sectionSpan(bad[0..len], dir, 1);
    }
}

test "add rechaza metadatos que no cuadran con los datos" {
    const payload = [_]u8{ 1, 2, 3, 4 };
    var doc = kati.section.Doc.init();
    try std.testing.expectError(error.SectionCountMismatch, doc.add(1, 4, 1, 4, &payload, 8));
    try std.testing.expectError(error.SectionCountMismatch, doc.add(1, 4, 2, 4, &payload, 4));
}
