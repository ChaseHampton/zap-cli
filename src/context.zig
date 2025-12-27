const std = @import("std");

const Options = struct {
    project_root: []const u8,
    file: ?[]const u8,
    verbose: bool,
    dry_run: bool,
    tag: ?[]const u8,
    additonalTags: std.ArrayList([]const u8),
    pull: bool,
    no_cache: bool,
};

const Context = struct { gpa: std.mem.Allocator, opts: Options };
