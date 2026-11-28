//! Task counter: an example of a WebAssembly plugin for Outliner.
//! SPDX-License-Identifier: AGPL-3.0-or-later
//!
//! Build:
//!   zig build-exe plugin.zig -target wasm32-freestanding -O ReleaseSmall \
//!       -fno-entry -rdynamic -femit-bin=plugin.wasm
//!
//! The module imports its host functions from the module "outliner". The
//! host writes a text into a buffer of the module and gives its length, or
//! -1 when the call is blocked.

extern "outliner" fn notify(ptr: [*]const u8, len: usize) i32;
extern "outliner" fn page_current(buf: [*]u8, cap: usize) i32;
extern "outliner" fn page_read(name: [*]const u8, name_len: usize, buf: [*]u8, cap: usize) i32;
extern "outliner" fn command_add(label: [*]const u8, len: usize, id: i32) i32;

var name_buf: [512]u8 = undefined;
var text_buf: [262144]u8 = undefined;
var msg_buf: [160]u8 = undefined;

export fn init() void {
    const label = "Count the tasks of this page";
    _ = command_add(label.ptr, label.len, 1);
}

fn startsWith(text: []const u8, word: []const u8) bool {
    if (text.len < word.len + 1) return false;
    for (word, 0..) |c, i| {
        if (text[i] != c) return false;
    }
    return text[word.len] == ' ';
}

fn put(out: []u8, pos: *usize, text: []const u8) void {
    for (text) |c| {
        if (pos.* < out.len) {
            out[pos.*] = c;
            pos.* += 1;
        }
    }
}

fn putInt(out: []u8, pos: *usize, value: usize) void {
    var digits: [20]u8 = undefined;
    var n = value;
    var i: usize = digits.len;
    while (true) {
        i -= 1;
        digits[i] = @intCast('0' + n % 10);
        n /= 10;
        if (n == 0) break;
    }
    put(out, pos, digits[i..]);
}

export fn run(cmd: i32) void {
    if (cmd != 1) return;
    const name_len = page_current(&name_buf, name_buf.len);
    if (name_len <= 0) return;
    const got = page_read(&name_buf, @intCast(name_len), &text_buf, text_buf.len);
    if (got < 0) return;
    const len: usize = @min(@as(usize, @intCast(got)), text_buf.len);
    const text = text_buf[0..len];
    var open: usize = 0;
    var done: usize = 0;
    var i: usize = 0;
    while (i < len) {
        // Step over the indent and the bullet of the line.
        var j = i;
        while (j < len and (text[j] == ' ' or text[j] == '\t')) j += 1;
        if (j + 1 < len and text[j] == '-' and text[j + 1] == ' ') {
            const rest = text[j + 2 ..];
            if (startsWith(rest, "TODO") or startsWith(rest, "DOING") or startsWith(rest, "LATER") or startsWith(rest, "NOW")) open += 1;
            if (startsWith(rest, "DONE")) done += 1;
        }
        while (i < len and text[i] != '\n') i += 1;
        i += 1;
    }
    var pos: usize = 0;
    putInt(&msg_buf, &pos, open);
    put(&msg_buf, &pos, " open tasks and ");
    putInt(&msg_buf, &pos, done);
    put(&msg_buf, &pos, " done tasks on this page.");
    _ = notify(&msg_buf, pos);
}
