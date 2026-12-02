export fn bundleEntry(ref: ?*anyopaque) callconv(.c) bool {
    _ = ref;
    return true;
}

export fn bundleExit() callconv(.c) bool {
    return true;
}
