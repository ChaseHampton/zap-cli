const std = @import("std");
const appCtx = @import("src/context.zig");
const command = @import("src/command.zig");

pub const Parsed = struct {
    opts: appCtx.Options,
    cmd: command.Command,
};
pub fn parse(alloc: std.mem.Allocator, args: []const []const u8) !Parsed {

};
