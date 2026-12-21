const std = @import("std");
const syn = @import("syntax.zig");
const log = std.log.scoped(.analysis);

pub const Count = struct {
    files: u64 = 0,
    lines: u64 = 0,
    comments: u64 = 0,
    blanks: u64 = 0,

    pub fn loc(self: Count) u64 {
        return self.lines - self.comments - self.blanks;
    }

    pub fn aggregate(self: Count, accum: *Count) void {
        accum.*.files += self.files;
        accum.*.lines += self.lines;
        accum.*.comments += self.comments;
        accum.*.blanks += self.blanks;
    }

    pub const header: []const u8 = "Extension  | Files      | Lines      | Code       | Comments   | Blanks    \n";

    pub const ruler: []const u8 = "-----------+------------+------------+------------+------------+-----------\n";

    pub fn format(self: Count, writer: *std.Io.Writer, label: []const u8) !void {
        try writer.print("{s:<10} | {d:10} | {d:10} | {d:10} | {d:10} | {d:10}\n", .{ label, self.files, self.lines, self.loc(), self.comments, self.blanks });
    }
};

pub const Analyzer = struct {
    arena: std.heap.ArenaAllocator = undefined,
    syntaxes: syn.SyntaxMap = undefined,
    in_block_comment: bool = false,
    counts: std.StringHashMap(Count) = undefined,

    const whitespace = "\r\t ";

    pub fn init(allocator: std.mem.Allocator, syntaxes: syn.SyntaxMap) Analyzer {
        return .{ .arena = .init(allocator), .syntaxes = syntaxes, .counts = .init(allocator) };
    }

    pub fn deinit(self: *Analyzer) void {
        self.arena.deinit();
        self.counts.deinit();
    }

    pub fn update(self: *Analyzer, io: std.Io, dir: std.Io.Dir, path: []const u8) !void {
        const extension = std.fs.path.extension(path);

        if (self.syntaxes.get(extension)) |syntax| {
            const count_entry = try self.counts.getOrPut(extension);

            if (!count_entry.found_existing) {
                count_entry.value_ptr.* = .{};
            }
            count_entry.value_ptr.files += 1;

            const file = try dir.openFile(io, path, .{});
            defer file.close(io);
            var reader = file.reader(io, &.{});

            self.in_block_comment = false;

            const allocator = self.arena.allocator();
            defer _ = self.arena.reset(.retain_capacity);

            const tmp_buf = try reader.interface.readAllocAll(allocator, try file.length(io));
            var tmp_reader = std.Io.Reader.fixed(tmp_buf);

            while (try tmp_reader.takeDelimiter('\n')) |line| {
                self._analyze_line(line, syntax, count_entry.value_ptr);
            }
        } else {
            log.debug("Ignoring unknown extension for analysis: {s} of {s}", .{ extension, path });
        }
    }

    fn _analyze_line(self: *Analyzer, line: []const u8, syntax: syn.Syntax, count: *Count) void {
        count.lines += 1;

        if (line.len < 1) {
            count.blanks += 1;
            return;
        }

        var contains_code = false;
        var cur_idx: usize = 0;

        while (cur_idx < line.len) {
            if (!self.in_block_comment) {
                if (std.mem.findNonePos(u8, line, cur_idx, whitespace)) |non_space_idx| {
                    cur_idx = non_space_idx;
                } else {
                    if (cur_idx == 0) {
                        count.blanks += 1;
                        return;
                    }

                    break;
                }

                const line_comment_start_idx = if (syntax.line_comment) |l| std.mem.findPos(u8, line, cur_idx, l) else null;
                const block_comment_start_idx = if (syntax.block_comment) |b| std.mem.findPos(u8, line, cur_idx, b.start) else null;

                const earliest_comment_start_idx = @min(line_comment_start_idx orelse line.len, block_comment_start_idx orelse line.len);

                if (earliest_comment_start_idx > cur_idx) {
                    contains_code = true;
                }

                if (line_comment_start_idx) |start_idx| {
                    if (start_idx == earliest_comment_start_idx) {
                        break; // Only line comment left
                    }
                }

                if (block_comment_start_idx) |start_idx| {
                    if (start_idx == earliest_comment_start_idx) {
                        cur_idx = start_idx + syntax.block_comment.?.start.len;
                        self.in_block_comment = true;
                        continue;
                    }
                }

                break; // Only non-comment left
            } else { // in_block_comment
                const ender = syntax.block_comment.?.end;

                if (std.mem.findPos(u8, line, cur_idx, ender)) |ender_idx| {
                    cur_idx = ender_idx + ender.len;
                    self.in_block_comment = false;
                    continue;
                }

                break; // Only block comment left
            }
        }

        if (!contains_code) {
            count.comments += 1;
        }

        return;
    }
};

test "Analyzer init/deinit" {
    var analyzer: Analyzer = .init(std.testing.allocator, syn.known_syntaxes);
    defer analyzer.deinit();
}

test "multiple blocks on a line" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();

    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "comment.html", .data = @embedFile("test_assets/blocks_comment.html") });
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "code.html", .data = @embedFile("test_assets/blocks_code.html") });

    var analyzer: Analyzer = .init(std.testing.allocator, syn.known_syntaxes);
    defer analyzer.deinit();

    try analyzer.update(std.testing.io, tmp.dir, "comment.html");
    try analyzer.update(std.testing.io, tmp.dir, "code.html");

    const count = analyzer.counts.get(".html").?;

    try std.testing.expectEqual(2, count.files);
    try std.testing.expectEqual(2, count.lines);
    try std.testing.expectEqual(1, count.comments);
    try std.testing.expectEqual(0, count.blanks);
}

fn testSingleIni(comptime name: []const u8) !void {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();

    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "asset.ini", .data = @embedFile("test_assets" ++ std.fs.path.sep_str ++ name ++ ".ini") });

    var analyzer: Analyzer = .init(std.testing.allocator, .initComptime(.{.{ ".ini", syn.Syntax{ .line_comment = ";" } }}));
    defer analyzer.deinit();

    try analyzer.update(std.testing.io, tmp.dir, "asset.ini");

    const count = analyzer.counts.get(".ini").?;

    try std.testing.expectEqual(1, count.files);
    try std.testing.expectEqual(2, count.lines);
    try std.testing.expectEqual(1, count.comments);
    try std.testing.expectEqual(0, count.blanks);
}

test "LF/noeol" {
    try testSingleIni("lf_noeol");
}

test "LF/eol" {
    try testSingleIni("lf_eol");
}

test "CRLF/noeol" {
    try testSingleIni("crlf_noeol");
}

test "CRLF/eol" {
    try testSingleIni("crlf_eol");
}
