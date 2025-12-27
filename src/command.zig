const std = @import("std");

const ServicesArg = struct { services: []const []const u8 };

const Command = union(enum) { build: ServicesArg, deploy: ServicesArg, help, version };
