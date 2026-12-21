const std = @import("std");

pub const Syntax = struct {
    line_comment: ?[]const u8 = null,
    block_comment: ?struct { start: []const u8, end: []const u8 } = null,

    const c_style: Syntax = .{ .line_comment = "//", .block_comment = .{ .start = "/*", .end = "*/" } };
};

pub const SyntaxMap = std.static_string_map.StaticStringMap(Syntax);

pub const known_syntaxes: SyntaxMap = .initComptime(.{
    .{ ".zig", Syntax{ .line_comment = "//", .block_comment = null } },
    .{ ".cs", Syntax.c_style },
    .{ ".rs", Syntax.c_style },
    .{ ".py", Syntax{ .line_comment = "#", .block_comment = null } },
    .{ ".js", Syntax.c_style },
    .{ ".ts", Syntax.c_style },
    .{ ".html", Syntax{ .line_comment = null, .block_comment = .{ .start = "<!--", .end = "-->" } } },
    .{ ".svelte", Syntax.c_style },
    .{ ".c", Syntax.c_style },
    .{ ".h", Syntax.c_style },
    .{ ".cpp", Syntax.c_style },
    .{ ".hs", Syntax{ .line_comment = "--", .block_comment = .{ .start = "{-", .end = "-}" } } },
    .{ ".sql", Syntax{ .line_comment = "--", .block_comment = null } },
    .{ ".jsonl", Syntax{ .line_comment = "//", .block_comment = null } },
    .{ ".jsonc", Syntax{ .line_comment = "//", .block_comment = null } },
    .{ ".java", Syntax.c_style },
    .{ ".css", Syntax{ .line_comment = null, .block_comment = .{ .start = "/*", .end = "*/" } } },
    .{ ".nix", Syntax{ .line_comment = "#", .block_comment = null } },
    .{ ".ps1", Syntax{ .line_comment = "#", .block_comment = .{ .start = "<#", .end = "#>" } } },
    .{ ".sh", Syntax{ .line_comment = "#", .block_comment = null } },
    .{ ".lua", Syntax{ .line_comment = "--", .block_comment = .{ .start = "--[[", .end = "]]" } } },
    .{ ".vim", Syntax{ .line_comment = "\"", .block_comment = null } },
});
