//! Zig client for SerpApi.com
//!
//! Scrape results from all major search engines through a fast, easy,
//! and complete API. This module is dependency-free: it only uses the
//! Zig standard library (std.http for HTTPS, std.json for decoding).

const std = @import("std");

pub const client = @import("client.zig");

pub const version = client.version;
pub const user_agent = client.user_agent;
pub const image_max_size = client.image_max_size;
pub const Client = client.Client;
pub const Param = client.Param;
pub const Error = client.Error;
pub const ErrorInfo = client.ErrorInfo;

test {
    std.testing.refAllDecls(@This());
}
