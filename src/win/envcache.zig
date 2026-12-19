//! WTF-8 copies of environment values, kept for the process lifetime because callers hold the slices.
//! A name whose value changed gets a fresh copy and the old one is left in place (still referenced).
//! Not thread-safe: the caller locks.
const std = @import("std");

pub const Cache = struct {
    const Entry = struct { name: []u8, value: [:0]u8 };
    entries: std.ArrayList(Entry) = .empty,

    /// The value of `name` as WTF-8, given its UTF-16 form; a null `wide` means the variable is unset.
    pub fn intern(self: *Cache, alloc: std.mem.Allocator, name: []const u8, wide: ?[]const u16) std.mem.Allocator.Error!?[:0]const u8 {
        const w = wide orelse return null;
        const fresh = try std.unicode.wtf16LeToWtf8AllocZ(alloc, w);
        for (self.entries.items) |*e| {
            if (!std.mem.eql(u8, e.name, name)) continue;
            if (std.mem.eql(u8, e.value, fresh)) {
                alloc.free(fresh);
            } else {
                e.value = fresh;
            }
            return e.value;
        }
        const owned = try alloc.dupe(u8, name);
        errdefer alloc.free(owned);
        try self.entries.append(alloc, .{ .name = owned, .value = fresh });
        return fresh;
    }
};

const testing = std.testing;
const W = std.unicode.wtf8ToWtf16LeStringLiteral;

test "intern converts UTF-16 to WTF-8 for CJK and Cyrillic values" {
    var c: Cache = .{};
    const a = std.heap.page_allocator;
    const path = (try c.intern(a, "LOCALAPPDATA", W("C:\\Users\\测试用户\\AppData\\Local"))).?;
    try testing.expectEqualStrings("C:\\Users\\测试用户\\AppData\\Local", path);
    try testing.expectEqual(@as(u8, 0), path[path.len]);
    const user = (try c.intern(a, "USERNAME", W("Иван Тест"))).?;
    try testing.expectEqualStrings("Иван Тест", user);
}

test "intern keeps a slice valid after the value changes and returns null for unset" {
    var c: Cache = .{};
    const a = std.heap.page_allocator;
    const first = (try c.intern(a, "ZMX_DIR", W("C:\\один"))).?;
    const again = (try c.intern(a, "ZMX_DIR", W("C:\\один"))).?;
    try testing.expectEqual(first.ptr, again.ptr);
    const next = (try c.intern(a, "ZMX_DIR", W("C:\\两"))).?;
    try testing.expectEqualStrings("C:\\один", first);
    try testing.expectEqualStrings("C:\\两", next);
    try testing.expect((try c.intern(a, "ZMX_NONE", null)) == null);
}

test "intern keeps an empty value distinct from unset" {
    var c: Cache = .{};
    const v = (try c.intern(std.heap.page_allocator, "E", &.{})).?;
    try testing.expectEqual(@as(usize, 0), v.len);
}
