export fn ModuleEntry(sharedLibraryHandle: ?*anyopaque) callconv(.c) bool {
    _ = sharedLibraryHandle;
    return true;
}

export fn ModuleExit() callconv(.c) bool {
    return true;
}
