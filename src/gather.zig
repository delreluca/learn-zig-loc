const std = @import("std");
const syn = @import("syntax.zig");
const log = std.log.scoped(.gather);

pub const Options = struct {
    include_dot_dirs: bool = false,
    excluded_dirs: std.StringHashMap(void) = undefined,
    excluded_files: std.StringHashMap(void) = undefined,
    excluded_exts: std.StringHashMap(void) = undefined,
    excluded_paths: std.StringHashMap(void) = undefined,

    pub fn init(allocator: std.mem.Allocator) Options {
        return .{
            .excluded_dirs = .init(allocator),
            .excluded_files = .init(allocator),
            .excluded_exts = .init(allocator),
            .excluded_paths = .init(allocator),
        };
    }

    pub fn deinit(self: *Options) void {
        self.excluded_dirs.deinit();
        self.excluded_files.deinit();
        self.excluded_exts.deinit();
        self.excluded_paths.deinit();
    }
};

pub const Gatherer = struct {
    opts: Options = undefined,
    paths: std.ArrayList([]const u8) = undefined,

    pub fn init(allocator: std.mem.Allocator, opts: Options) !Gatherer {
        return .{ .paths = try .initCapacity(allocator, 1024), .opts = opts };
    }

    pub fn deinit(self: *Gatherer, allocator: std.mem.Allocator) void {
        for (self.paths.items) |path| {
            allocator.free(path);
        }

        self.paths.deinit(allocator);
    }

    pub fn gather(self: *Gatherer, io: std.Io, dir: std.Io.Dir, allocator: std.mem.Allocator, syntaxes: syn.SyntaxMap) !void {
        var walker = try dir.walkSelectively(allocator);
        defer walker.deinit();

        while (try walker.next(io)) |entry| {
            if (self.opts.excluded_paths.contains(entry.path)) {
                log.info("Skipping explicitly excluded path {s}", .{entry.path});
                continue;
            }

            if (entry.kind == .directory) {
                if (self.opts.excluded_dirs.contains(entry.basename)) {
                    log.info("Skipping explicitly excluded directory {s} at {s}", .{ entry.basename, entry.path });
                } else if (self.opts.include_dot_dirs or !std.mem.startsWith(u8, entry.basename, ".")) {
                    try walker.enter(io, entry);
                }
            } else if (entry.kind == .file) {
                if (self.opts.excluded_files.contains(entry.basename)) {
                    log.info("Skipping explicitly excluded file {s} at {s}", .{ entry.basename, entry.path });
                } else {
                    const extension = std.fs.path.extension(entry.path);

                    if (self.opts.excluded_exts.contains(if (extension.len > 0) extension[1..] else "")) {
                        log.debug("Skipping explicitly excluded extension {s} at {s}", .{ extension, entry.path });
                    } else if (syntaxes.has(extension)) {
                        try self.paths.append(allocator, try allocator.dupe(u8, entry.path));
                    }
                }
            }
        }
    }
};

test "excluded_paths only matches exact path" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();

    try tmp.dir.createDir(std.testing.io, "level1", .default_dir);
    try tmp.dir.createDir(std.testing.io, ".covert", .default_dir);

    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "specific.txt", .data = "foo" });
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "level1/file.txt", .data = "bar" });
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "level1/specific.txt", .data = "baz" });

    var opts: Options = .init(std.testing.allocator);
    defer opts.deinit();

    opts.include_dot_dirs = true;
    try opts.excluded_paths.put("specific.txt", {});

    var gatherer: Gatherer = try .init(std.testing.allocator, opts);
    defer gatherer.deinit(std.testing.allocator);

    try gatherer.gather(std.testing.io, tmp.dir, std.testing.allocator, .initComptime(.{.{ ".txt", syn.Syntax{} }}));

    try std.testing.expectEqual(gatherer.paths.items.len, 2);
}

test "combine include_dot_dirs and exclude_dir" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();

    try tmp.dir.createDir(std.testing.io, ".forgetmenot", .default_dir);
    try tmp.dir.createDir(std.testing.io, ".covert", .default_dir);

    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = ".forgetmenot/file.txt", .data = "foo" });
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = ".covert/file.txt", .data = "bar" });
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "file.txt", .data = "baz" });

    var opts: Options = .init(std.testing.allocator);
    defer opts.deinit();

    opts.include_dot_dirs = true;
    try opts.excluded_dirs.put(".covert", {});

    var gatherer: Gatherer = try .init(std.testing.allocator, opts);
    defer gatherer.deinit(std.testing.allocator);

    try gatherer.gather(std.testing.io, tmp.dir, std.testing.allocator, .initComptime(.{.{ ".txt", syn.Syntax{} }}));

    try std.testing.expectEqual(gatherer.paths.items.len, 2);
}
