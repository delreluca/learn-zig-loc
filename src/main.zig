const std = @import("std");
const ana = @import("analysis.zig");
const args = @import("args.zig");
const gather = @import("gather.zig");
const syn = @import("syntax.zig");
const log = std.log.scoped(.cli);

fn analyze(io: std.Io, analyzer: *ana.Analyzer, dir: std.Io.Dir, paths: [][]const u8) !void {
    for (paths) |path| {
        try analyzer.update(io, dir, path);
    }
}

pub fn main(init: std.process.Init) !u8 {
    var options = args.parse(init.gpa, init.minimal.args) catch |err| switch (err) {
        error.UsageShown => return 1,
        error.ArgumentError => return 2,
        else => return err,
    };
    defer options.deinit();

    const dir = try std.Io.Dir.cwd().openDir(init.io, options.path, .{});
    defer dir.close(init.io);

    var gatherer: gather.Gatherer = try .init(init.gpa, options.gather_options);
    defer gatherer.deinit(init.gpa);

    try gatherer.gather(init.io, dir, init.gpa, syn.known_syntaxes);
    const n_paths = gatherer.paths.items.len;

    if (n_paths < 1) {
        log.warn("No files found", .{});
        return 0;
    }

    log.info("Found {d} files", .{n_paths});

    const max_job_count = options.job_count;
    const chunk_size = @divCeil(n_paths, max_job_count);
    log.info("{d} job{s} requested, chunk size is {d}", .{ max_job_count, if (max_job_count != 1) "s" else "", chunk_size });

    var analyzers = try std.ArrayList(ana.Analyzer).initCapacity(init.gpa, max_job_count);
    defer analyzers.deinit(init.gpa);
    defer for (analyzers.items) |*analyzer| analyzer.deinit();

    var threads = try std.ArrayList(std.Thread).initCapacity(init.gpa, max_job_count);
    defer threads.deinit(init.gpa);

    for (0..max_job_count) |i| {
        const lower: usize = i * chunk_size;
        const upper: usize = @min(n_paths, (i + 1) * chunk_size);

        if (lower >= n_paths) {
            break;
        }

        try analyzers.append(init.gpa, .init(init.gpa, syn.known_syntaxes));

        log.debug("Chunk #{d}: [{d}, {d})", .{ i + 1, lower, upper });

        try threads.append(init.gpa, try std.Thread.spawn(.{}, analyze, .{ init.io, &analyzers.items[i], dir, gatherer.paths.items[lower..upper] }));
    }

    var counts: std.StringArrayHashMapUnmanaged(ana.Count) = try .init(init.gpa, &.{}, &.{});
    defer counts.deinit(init.gpa);
    var total: ana.Count = .{};

    for (threads.items, 0..) |thread, idx| {
        thread.join();

        var it = analyzers.items[idx].counts.iterator();

        while (it.next()) |individual_count_kv| {
            const count = try counts.getOrPut(init.gpa, individual_count_kv.key_ptr.*);

            if (!count.found_existing) {
                count.value_ptr.* = .{};
            }
            individual_count_kv.value_ptr.*.aggregate(count.value_ptr);
            individual_count_kv.value_ptr.*.aggregate(&total);
        }
    }

    const sorted_keys = try init.gpa.dupe([]const u8, counts.keys());
    defer init.gpa.free(sorted_keys);

    const SortContext = struct { map: std.StringArrayHashMapUnmanaged(ana.Count), opts: args.Options };
    std.mem.sort([]const u8, sorted_keys, SortContext{ .map = counts, .opts = options }, struct {
        fn field(sort_by: args.SortBy, count: ana.Count) u64 {
            return switch (sort_by) {
                .files => count.files,
                .lines => count.lines,
                .loc => count.loc(),
                .comments => count.comments,
                .blanks => count.blanks,
            };
        }
        fn lessThan(ctx: SortContext, a: []const u8, b: []const u8) bool {
            const count_a = ctx.map.get(a).?;
            const count_b = ctx.map.get(b).?;
            const asc_result = field(ctx.opts.sort_by, count_a) < field(ctx.opts.sort_by, count_b);
            return if (ctx.opts.sort_descending) !asc_result else asc_result;
        }
    }.lessThan);

    var stdout_buf: [1024]u8 = undefined;
    var stdout = std.Io.File.stdout().writer(init.io, &stdout_buf);
    const writer = &stdout.interface;

    _ = try writer.write(ana.Count.header);
    _ = try writer.write(ana.Count.ruler);

    for (sorted_keys) |extension| {
        try counts.get(extension).?.format(writer, if (extension.len > 0) extension[1..] else extension);
    }

    _ = try writer.write(ana.Count.ruler);
    try total.format(writer, "(total)");

    try writer.flush();

    return 0;
}

test {
    std.testing.refAllDecls(@This());
}
