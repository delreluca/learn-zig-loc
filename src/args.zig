const std = @import("std");
const gather = @import("gather.zig");
const log = std.log.scoped(.arguments);

pub const SortBy = enum { files, lines, loc, comments, blanks };
pub const Options = struct {
    job_count: usize = undefined,
    path: []const u8 = ".",
    sort_by: SortBy = .loc,
    sort_descending: bool = false,
    gather_options: gather.Options = undefined,

    pub fn init(allocator: std.mem.Allocator) !Options {
        return .{
            .job_count = std.Thread.getCpuCount() catch 1,
            .gather_options = .init(allocator),
        };
    }

    pub fn deinit(self: *Options) void {
        self.gather_options.deinit();
    }
};

const InputType = enum { arg, path, arg_or_path };
const ArgState = union(enum) {
    expect_program_name,
    expect_input: InputType,
    expect_job_count: InputType,
    expect_sort_by: InputType,
    expect_exclude_dir: InputType,
    expect_exclude_file: InputType,
    expect_exclude_ext: InputType,
    expect_exclude_path: InputType,
    done,
    show_usage,
};

pub fn parse(allocator: std.mem.Allocator, args: std.process.Args) !Options {
    var options: Options = try .init(allocator);
    var arg_state: ArgState = .expect_program_name;
    var program_name: []const u8 = undefined;

    var it = args.iterate();
    while (it.next()) |arg| {
        arg_state = switch (arg_state) {
            .expect_program_name => program_name: {
                program_name = arg;
                break :program_name .{ .expect_input = .arg_or_path };
            },
            .expect_input => |input_type| input: {
                if (input_type != .path) {
                    if (std.mem.eql(u8, arg, "--")) break :input .{ .expect_input = .path };
                    if (std.mem.eql(u8, arg, "--help")) break :input .show_usage;
                    if (std.mem.eql(u8, arg, "-j")) break :input .{ .expect_job_count = input_type };
                    if (std.mem.eql(u8, arg, "-s")) break :input .{ .expect_sort_by = input_type };
                    if (std.mem.eql(u8, arg, "--exclude-dir")) break :input .{ .expect_exclude_dir = input_type };
                    if (std.mem.eql(u8, arg, "--exclude-file")) break :input .{ .expect_exclude_file = input_type };
                    if (std.mem.eql(u8, arg, "--exclude-ext")) break :input .{ .expect_exclude_ext = input_type };
                    if (std.mem.eql(u8, arg, "--exclude-path")) break :input .{ .expect_exclude_path = input_type };

                    if (std.mem.eql(u8, arg, "-d")) {
                        options.sort_descending = true;
                        break :input arg_state;
                    }
                    if (std.mem.eql(u8, arg, "-a")) {
                        options.gather_options.include_dot_dirs = true;
                        break :input arg_state;
                    }
                }

                if (input_type != .arg) {
                    options.path = arg;

                    break :input if (input_type == .path) .done else .{ .expect_input = .arg };
                }

                log.err("Illegal flag {s}", .{arg});
                return error.ArgumentError;
            },
            .expect_job_count => |input_type| job_count: {
                options.job_count = std.fmt.parseInt(u8, arg, 10) catch |err| {
                    log.err("Could not parse job count to -j: {s} [{any}]", .{ arg, err });
                    return error.ArgumentError;
                };

                break :job_count .{ .expect_input = input_type };
            },
            .expect_exclude_dir => |input_type| exclude_dir: {
                try options.gather_options.excluded_dirs.put(arg, {});

                break :exclude_dir .{ .expect_input = input_type };
            },
            .expect_exclude_file => |input_type| exclude_file: {
                try options.gather_options.excluded_files.put(arg, {});

                break :exclude_file .{ .expect_input = input_type };
            },
            .expect_exclude_ext => |input_type| exclude_ext: {
                try options.gather_options.excluded_exts.put(arg, {});

                break :exclude_ext .{ .expect_input = input_type };
            },
            .expect_exclude_path => |input_type| exclude_path: {
                try options.gather_options.excluded_paths.put(arg, {});

                break :exclude_path .{ .expect_input = input_type };
            },
            .expect_sort_by => |input_type| sort_by: {
                if (std.meta.stringToEnum(SortBy, arg)) |sort_by| {
                    options.sort_by = sort_by;
                    break :sort_by .{ .expect_input = input_type };
                }

                log.err("Unknown sort field {s}", .{arg});
                return error.ArgumentError;
            },
            .done => {
                log.err("Additional argument after done {s}", .{arg});
                return error.ArgumentError;
            },
            .show_usage => .show_usage,
        };
    }

    return switch (arg_state) {
        .done => options,
        .expect_input => options,
        .expect_program_name => options,
        .expect_job_count => {
            log.err("Waiting for argument to -j", .{});
            return error.ArgumentError;
        },
        .expect_sort_by => {
            log.err("Waiting for argument to -s", .{});
            return error.ArgumentError;
        },
        .expect_exclude_dir => {
            log.err("Waiting for argument to --exclude-dir", .{});
            return error.ArgumentError;
        },
        .expect_exclude_file => {
            log.err("Waiting for argument to --exclude-file", .{});
            return error.ArgumentError;
        },
        .expect_exclude_ext => {
            log.err("Waiting for argument to --exclude-ext", .{});
            return error.ArgumentError;
        },
        .expect_exclude_path => {
            log.err("Waiting for argument to --exclude-path", .{});
            return error.ArgumentError;
        },
        .show_usage => {
            std.debug.print("usage: {s} [-s <ORDER>] [-d] [-a] [--exclude-dir <NODIR>] [--exclude-file <NOFILE>] [--exclude-ext <NOEXT>] [--exclude-path <NOPATH>] [-j <NJOBS>] [[--] <PATH>]\n", .{program_name});
            std.debug.print("       {s} --help\n", .{program_name});
            std.debug.print("\n", .{});
            std.debug.print(" PARAMETERS\n", .{});
            std.debug.print("   <ORDER>\tCount to sort by, one of: files, lines, loc (default), comments, blanks\n", .{});
            std.debug.print("   <NODIR>\tDirectories of this name will be excluded\n", .{});
            std.debug.print("   <NOFILE>\tFiles of this name will be excluded\n", .{});
            std.debug.print("   <NOEXT>\tFiles with this extension (stated without initial dot) will be excluded\n", .{});
            std.debug.print("   <NOPATH>\tFiles/directories at this path relative to <PATH>  will be excluded\n", .{});
            std.debug.print("   <NJOBS>\tSpawn up to this many threads for calculation (default: number of processors)\n", .{});
            std.debug.print("   <PATH>\tDirectory to count lines in (default: working directory)\n", .{});
            std.debug.print("\n", .{});
            std.debug.print(" FLAGS\n", .{});
            std.debug.print("   --\tStop parsing more flags and state <PATH> directly\n", .{});
            std.debug.print("   -s\tSpecify <ORDER>\n", .{});
            std.debug.print("   -d\tOrder descendingly (instead of ascendingly)\n", .{});
            std.debug.print("   -a\tInclude hidden directories starting with a dot\n", .{});
            std.debug.print("   -j\tSpecify <NJOBS>\n", .{});
            std.debug.print("\n", .{});
            std.debug.print("   --exclude-dir\tSpecify <NODIR>; can be passed multiple times\n", .{});
            std.debug.print("   --exclude-file\tSpecify <NOFILE>; can be passed multiple times\n", .{});
            std.debug.print("   --exclude-ext\tSpecify <NOEXT>; can be passed multiple times\n", .{});
            std.debug.print("   --exclude-path\tSpecify <NOPATH>; can be passed multiple times\n", .{});
            std.debug.print("\n", .{});
            std.debug.print("   --help\tShow this help and exit\n", .{});
            std.debug.print("\n", .{});
            std.debug.print(" EXAMPLE\n", .{});
            std.debug.print("   {s} -s lines -d -j 2 --exclude-file spec.json --exclude-dir tests my-code\n", .{program_name});
            std.debug.print("\n", .{});
            std.debug.print(" EXIT CODES\n", .{});
            std.debug.print("   0\tSuccess (output to stdout, logs to stderr)\n", .{});
            std.debug.print("   1\tError parsing arguments\n", .{});
            std.debug.print("   2\tHelp shown\n", .{});
            return error.UsageShown;
        },
    };
}
