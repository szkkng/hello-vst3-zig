const std = @import("std");
const builtin = @import("builtin");
const vst3 = @import("vst3_zig");

comptime {
    switch (builtin.os.tag) {
        .macos => _ = @import("macos.zig"),
        .linux => _ = @import("linux.zig"),
        .windows => {},
        else => @compileError("unsupported VST3 platform"),
    }
}

const plugin_api = vst3.plugin_api;

export fn GetPluginFactory() callconv(plugin_api) *vst3.IPluginFactory {
    return @ptrCast(&factory.interface);
}

const factory = struct {
    const vendor = "Kengo";
    const class_name = "Hello Gain";
    const gain_cid = vst3.inlineUid(0x53e3448f, 0x16d74e86, 0x942ae289, 0x5671cf7b);
    var interface: vst3.IPluginFactory2 = .{ .vtable = &vtable };

    const vtable: vst3.IPluginFactory2.VTable = .{
        .queryInterface = queryInterface,
        .addRef = addRef,
        .release = release,

        .getFactoryInfo = getFactoryInfo,
        .countClasses = countClasses,
        .getClassInfo = getClassInfo,
        .createInstance = createInstance,

        .getClassInfo2 = getClassInfo2,
    };

    fn queryInterface(
        this_interface: *anyopaque,
        iid: *const vst3.TUID,
        obj: *?*anyopaque,
    ) callconv(plugin_api) vst3.TResult {
        obj.* = null;

        if (!matches(iid, &vst3.FUnknown.iid) and
            !matches(iid, &vst3.IPluginFactory.iid) and
            !matches(iid, &vst3.IPluginFactory2.iid)) return .no_interface;

        obj.* = this_interface;
        _ = addRef(this_interface);
        return .result_ok;
    }

    // Match the SDK's static factory (pluginfactory_constexpr.h), where NonDestroyable returns 1000.
    fn addRef(this_interface: *anyopaque) callconv(plugin_api) u32 {
        _ = this_interface;
        return 1000;
    }

    fn release(this_interface: *anyopaque) callconv(plugin_api) u32 {
        _ = this_interface;
        return 1000;
    }

    fn getFactoryInfo(this_interface: *anyopaque, info: *vst3.PFactoryInfo) callconv(plugin_api) vst3.TResult {
        _ = this_interface;

        info.* = std.mem.zeroes(vst3.PFactoryInfo);
        copyAsciiZ(&info.vendor, vendor);
        info.flags = vst3.default_factory_flags;
        return .result_ok;
    }

    fn countClasses(this_interface: *anyopaque) callconv(plugin_api) i32 {
        _ = this_interface;
        return 1;
    }

    fn getClassInfo(
        this_interface: *anyopaque,
        index: i32,
        info: *vst3.PClassInfo,
    ) callconv(plugin_api) vst3.TResult {
        _ = this_interface;
        if (index != 0) return .invalid_argument;

        info.* = std.mem.zeroes(vst3.PClassInfo);
        info.cid = gain_cid;
        info.cardinality = .many_instances;
        copyAsciiZ(&info.category, vst3.audio_effect_class);
        copyAsciiZ(&info.name, class_name);
        return .result_ok;
    }

    fn getClassInfo2(
        this_interface: *anyopaque,
        index: i32,
        info: *vst3.PClassInfo2,
    ) callconv(plugin_api) vst3.TResult {
        _ = this_interface;
        if (index != 0) return .invalid_argument;

        info.* = std.mem.zeroes(vst3.PClassInfo2);
        info.cid = gain_cid;
        info.cardinality = .many_instances;
        copyAsciiZ(&info.category, vst3.audio_effect_class);
        copyAsciiZ(&info.name, class_name);
        copyAsciiZ(&info.sub_categories, vst3.plug_type.fx);
        copyAsciiZ(&info.vendor, vendor);
        copyAsciiZ(&info.version, "1.0.0");
        copyAsciiZ(&info.sdk_version, vst3.sdk_version.string);
        return .result_ok;
    }

    fn createInstance(
        this_interface: *anyopaque,
        cid: *const vst3.TUID,
        iid: *const vst3.TUID,
        obj: *?*anyopaque,
    ) callconv(plugin_api) vst3.TResult {
        _ = this_interface;
        obj.* = null;
        if (!matches(cid, &gain_cid)) return .no_interface;

        const gain = std.heap.page_allocator.create(Gain) catch return .out_of_memory;
        gain.* = .{};
        defer _ = component.f_unknown.release(&gain.component);
        return component.f_unknown.queryInterface(&gain.component, iid, obj);
    }
};

const gain_parameter = struct {
    const id: vst3.ParamID = 102;
    const min_db: f64 = -60.0;
    const max_db: f64 = 12.0;
    const unit = "dB";
    const default_normalized = fromDb(0.0);

    fn toDb(normalized: f64) f64 {
        return min_db + normalized * (max_db - min_db);
    }

    fn fromDb(db: f64) f64 {
        return (db - min_db) / (max_db - min_db);
    }

    fn toAmplitude(normalized: f64) f32 {
        return @floatCast(std.math.pow(f64, 10.0, toDb(normalized) / 20.0));
    }
};

const Gain = struct {
    component: vst3.IComponent = .{ .vtable = &component.vtable },
    processor: vst3.IAudioProcessor = .{ .vtable = &processor.vtable },
    controller: vst3.IEditController = .{ .vtable = &controller.vtable },
    process_context_requirements: vst3.IProcessContextRequirements = .{ .vtable = &process_context_requirements.vtable },

    applied: std.atomic.Value(f64) = .init(gain_parameter.default_normalized),
    displayed: f64 = gain_parameter.default_normalized,
    refs: std.atomic.Value(u32) = .init(1),

    fn supportsBus(media_type: vst3.MediaType, dir: vst3.BusDirection) bool {
        return media_type == .audio and (dir == .input or dir == .output);
    }

    fn FUnknownImpl(comptime field: []const u8) type {
        return struct {
            fn owner(this_interface: *anyopaque) *Gain {
                const iface: *@FieldType(Gain, field) = @ptrCast(@alignCast(this_interface));
                return @alignCast(@fieldParentPtr(field, iface));
            }

            fn queryInterface(
                this_interface: *anyopaque,
                iid: *const vst3.TUID,
                obj: *?*anyopaque,
            ) callconv(plugin_api) vst3.TResult {
                const gain = owner(this_interface);
                obj.* = if (matches(iid, &vst3.FUnknown.iid) or
                    matches(iid, &vst3.IPluginBase.iid) or
                    matches(iid, &vst3.IComponent.iid))
                    &gain.component
                else if (matches(iid, &vst3.IAudioProcessor.iid))
                    &gain.processor
                else if (matches(iid, &vst3.IEditController.iid))
                    &gain.controller
                else if (matches(iid, &vst3.IProcessContextRequirements.iid))
                    &gain.process_context_requirements
                else
                    null;
                if (obj.* == null) return .no_interface;

                _ = addRef(this_interface);
                return .result_ok;
            }

            fn addRef(this_interface: *anyopaque) callconv(plugin_api) u32 {
                return owner(this_interface).refs.fetchAdd(1, .monotonic) + 1;
            }

            fn release(this_interface: *anyopaque) callconv(plugin_api) u32 {
                const gain = owner(this_interface);
                const remaining = gain.refs.fetchSub(1, .acq_rel) - 1;
                if (remaining == 0) std.heap.page_allocator.destroy(gain);
                return remaining;
            }
        };
    }
};

const plugin_base = struct {
    fn initialize(this_interface: *anyopaque, context: *vst3.FUnknown) callconv(plugin_api) vst3.TResult {
        _ = this_interface;
        _ = context;
        return .result_ok;
    }

    fn terminate(this_interface: *anyopaque) callconv(plugin_api) vst3.TResult {
        _ = this_interface;
        return .result_ok;
    }
};

const component = struct {
    const f_unknown = Gain.FUnknownImpl("component");

    const vtable: vst3.IComponent.VTable = .{
        .queryInterface = f_unknown.queryInterface,
        .addRef = f_unknown.addRef,
        .release = f_unknown.release,

        .initialize = plugin_base.initialize,
        .terminate = plugin_base.terminate,

        .getControllerClassId = getControllerClassId,
        .setIoMode = setIoMode,
        .getBusCount = getBusCount,
        .getBusInfo = getBusInfo,
        .getRoutingInfo = getRoutingInfo,
        .activateBus = activateBus,
        .setActive = setActive,
        .setState = setState,
        .getState = getState,
    };

    fn getControllerClassId(this_interface: *anyopaque, class_id: *vst3.TUID) callconv(plugin_api) vst3.TResult {
        _ = this_interface;
        _ = class_id;
        return .not_implemented;
    }

    fn setIoMode(this_interface: *anyopaque, mode: vst3.IoMode) callconv(plugin_api) vst3.TResult {
        _ = this_interface;
        _ = mode;
        return .result_ok;
    }

    fn getBusCount(
        this_interface: *anyopaque,
        media_type: vst3.MediaType,
        dir: vst3.BusDirection,
    ) callconv(plugin_api) i32 {
        _ = this_interface;
        return @intFromBool(Gain.supportsBus(media_type, dir));
    }

    fn getBusInfo(
        this_interface: *anyopaque,
        media_type: vst3.MediaType,
        dir: vst3.BusDirection,
        index: i32,
        bus: *vst3.BusInfo,
    ) callconv(plugin_api) vst3.TResult {
        _ = this_interface;
        if (index != 0 or !Gain.supportsBus(media_type, dir)) return .invalid_argument;

        bus.* = std.mem.zeroes(vst3.BusInfo);
        bus.media_type = media_type;
        bus.direction = dir;
        bus.channel_count = 2;
        bus.bus_type = .main;
        bus.flags = .{ .default_active = true };
        copyAsciiZ(&bus.name, if (dir == .input) "Stereo In" else "Stereo Out");
        return .result_ok;
    }

    fn getRoutingInfo(
        this_interface: *anyopaque,
        in_info: *vst3.RoutingInfo,
        out_info: *vst3.RoutingInfo,
    ) callconv(plugin_api) vst3.TResult {
        _ = this_interface;
        _ = in_info;
        _ = out_info;
        return .not_implemented;
    }

    fn activateBus(
        this_interface: *anyopaque,
        media_type: vst3.MediaType,
        dir: vst3.BusDirection,
        index: i32,
        state: vst3.TBool,
    ) callconv(plugin_api) vst3.TResult {
        _ = this_interface;
        _ = state;
        if (index != 0 or !Gain.supportsBus(media_type, dir)) return .invalid_argument;
        return .result_ok;
    }

    fn setActive(this_interface: *anyopaque, state: vst3.TBool) callconv(plugin_api) vst3.TResult {
        _ = this_interface;
        _ = state;
        return .result_ok;
    }

    fn setState(this_interface: *anyopaque, state: ?*vst3.IBStream) callconv(plugin_api) vst3.TResult {
        const stream = state orelse return .invalid_argument;
        var normalized: f64 = undefined;
        var num_read: i32 = 0;
        if (stream.vtable.read(stream, &normalized, @sizeOf(f64), &num_read) != .result_ok or
            num_read != @sizeOf(f64)) return .result_false;

        const gain = f_unknown.owner(this_interface);
        gain.applied.store(normalized, .monotonic);
        gain.displayed = normalized;
        return .result_ok;
    }

    fn getState(this_interface: *anyopaque, state: ?*vst3.IBStream) callconv(plugin_api) vst3.TResult {
        const stream = state orelse return .invalid_argument;
        var normalized: f64 = f_unknown.owner(this_interface).applied.load(.monotonic);
        var num_written: i32 = 0;
        if (stream.vtable.write(stream, &normalized, @sizeOf(f64), &num_written) != .result_ok or
            num_written != @sizeOf(f64)) return .result_false;
        return .result_ok;
    }
};

const processor = struct {
    const f_unknown = Gain.FUnknownImpl("processor");

    const vtable: vst3.IAudioProcessor.VTable = .{
        .queryInterface = f_unknown.queryInterface,
        .addRef = f_unknown.addRef,
        .release = f_unknown.release,

        .setBusArrangements = setBusArrangements,
        .getBusArrangement = getBusArrangement,
        .canProcessSampleSize = canProcessSampleSize,
        .getLatencySamples = getLatencySamples,
        .setupProcessing = setupProcessing,
        .setProcessing = setProcessing,
        .process = process,
        .getTailSamples = getTailSamples,
    };

    fn setBusArrangements(
        this_interface: *anyopaque,
        inputs: ?[*]vst3.SpeakerArrangement,
        num_ins: i32,
        outputs: ?[*]vst3.SpeakerArrangement,
        num_outs: i32,
    ) callconv(plugin_api) vst3.TResult {
        _ = this_interface;
        if (num_ins != 1 or num_outs != 1) return .result_false;

        const ins = inputs orelse return .invalid_argument;
        const outs = outputs orelse return .invalid_argument;
        return if (ins[0] == vst3.speaker_arr.stereo and outs[0] == vst3.speaker_arr.stereo)
            .result_ok
        else
            .result_false;
    }

    fn getBusArrangement(
        this_interface: *anyopaque,
        dir: vst3.BusDirection,
        index: i32,
        arr: *vst3.SpeakerArrangement,
    ) callconv(plugin_api) vst3.TResult {
        _ = this_interface;
        if (index != 0 or !Gain.supportsBus(.audio, dir))
            return .invalid_argument;

        arr.* = vst3.speaker_arr.stereo;
        return .result_ok;
    }

    fn canProcessSampleSize(
        this_interface: *anyopaque,
        symbolic_sample_size: vst3.SymbolicSampleSizes,
    ) callconv(plugin_api) vst3.TResult {
        _ = this_interface;
        return if (symbolic_sample_size == .sample32)
            .result_ok
        else
            .result_false;
    }

    fn getLatencySamples(this_interface: *anyopaque) callconv(plugin_api) u32 {
        _ = this_interface;
        return 0;
    }

    fn setupProcessing(
        this_interface: *anyopaque,
        setup: *vst3.ProcessSetup,
    ) callconv(plugin_api) vst3.TResult {
        return canProcessSampleSize(this_interface, setup.symbolic_sample_size);
    }

    fn setProcessing(this_interface: *anyopaque, state: vst3.TBool) callconv(plugin_api) vst3.TResult {
        _ = this_interface;
        _ = state;
        return .result_ok;
    }

    fn process(this_interface: *anyopaque, data: *vst3.ProcessData) callconv(plugin_api) vst3.TResult {
        const gain = f_unknown.owner(this_interface);
        if (lastGainValue(data.input_parameter_changes)) |normalized| {
            gain.applied.store(normalized, .monotonic);
        }

        if (data.num_samples <= 0 or data.num_inputs <= 0 or data.num_outputs <= 0) return .result_ok;
        if (data.symbolic_sample_size != .sample32) return .result_false;
        const inputs = data.inputs orelse return .invalid_argument;
        const outputs = data.outputs orelse return .invalid_argument;
        const input = &inputs[0];
        const output = &outputs[0];
        if (input.num_channels != 2 or output.num_channels != 2) return .result_ok;

        const amplitude = gain_parameter.toAmplitude(gain.applied.load(.monotonic));
        const num_samples: usize = @intCast(data.num_samples);
        const ins = input.channel_buffers.@"32" orelse return .invalid_argument;
        const outs = output.channel_buffers.@"32" orelse return .invalid_argument;
        output.silence_flags = input.silence_flags;
        for (0..2) |ch| {
            const out = outs[ch] orelse continue;
            if (ins[ch]) |in| {
                for (out[0..num_samples], in[0..num_samples]) |*dst, src| dst.* = src * amplitude;
            } else {
                @memset(out[0..num_samples], 0);
                output.silence_flags |= @as(u64, 1) << @intCast(ch);
            }
        }
        return .result_ok;
    }

    fn lastGainValue(input_changes: ?*vst3.IParameterChanges) ?f64 {
        const changes = input_changes orelse return null;

        const count = changes.vtable.getParameterCount(changes);
        var i: i32 = 0;
        while (i < count) : (i += 1) {
            const queue = changes.vtable.getParameterData(changes, i) orelse continue;
            if (queue.vtable.getParameterId(queue) != gain_parameter.id) continue;

            const points = queue.vtable.getPointCount(queue);
            if (points <= 0) return null;
            var offset: i32 = 0;
            var value: f64 = 0;
            if (queue.vtable.getPoint(queue, points - 1, &offset, &value) != .result_ok) return null;
            return value;
        }
        return null;
    }

    fn getTailSamples(this_interface: *anyopaque) callconv(plugin_api) u32 {
        _ = this_interface;
        return vst3.no_tail;
    }
};

const process_context_requirements = struct {
    const f_unknown = Gain.FUnknownImpl("process_context_requirements");

    const vtable: vst3.IProcessContextRequirements.VTable = .{
        .queryInterface = f_unknown.queryInterface,
        .addRef = f_unknown.addRef,
        .release = f_unknown.release,

        .getProcessContextRequirements = getProcessContextRequirements,
    };

    fn getProcessContextRequirements(this_interface: *anyopaque) callconv(plugin_api) vst3.IProcessContextRequirements.Flags {
        _ = this_interface;
        return .{};
    }
};

const controller = struct {
    const f_unknown = Gain.FUnknownImpl("controller");

    const vtable: vst3.IEditController.VTable = .{
        .queryInterface = f_unknown.queryInterface,
        .addRef = f_unknown.addRef,
        .release = f_unknown.release,

        .initialize = plugin_base.initialize,
        .terminate = plugin_base.terminate,

        .setComponentState = setComponentState,
        .setState = setState,
        .getState = getState,
        .getParameterCount = getParameterCount,
        .getParameterInfo = getParameterInfo,
        .getParamStringByValue = getParamStringByValue,
        .getParamValueByString = getParamValueByString,
        .normalizedParamToPlain = normalizedParamToPlain,
        .plainParamToNormalized = plainParamToNormalized,
        .getParamNormalized = getParamNormalized,
        .setParamNormalized = setParamNormalized,
        .setComponentHandler = setComponentHandler,
        .createView = createView,
    };

    fn setComponentState(this_interface: *anyopaque, state: ?*vst3.IBStream) callconv(plugin_api) vst3.TResult {
        _ = this_interface;
        _ = state;
        return .result_ok;
    }

    fn setState(this_interface: *anyopaque, state: ?*vst3.IBStream) callconv(plugin_api) vst3.TResult {
        _ = this_interface;
        _ = state;
        return .not_implemented;
    }

    fn getState(this_interface: *anyopaque, state: ?*vst3.IBStream) callconv(plugin_api) vst3.TResult {
        _ = this_interface;
        _ = state;
        return .not_implemented;
    }

    fn getParameterCount(this_interface: *anyopaque) callconv(plugin_api) i32 {
        _ = this_interface;
        return 1;
    }

    fn getParameterInfo(
        this_interface: *anyopaque,
        param_index: i32,
        info: *vst3.ParameterInfo,
    ) callconv(plugin_api) vst3.TResult {
        _ = this_interface;
        if (param_index != 0) return .invalid_argument;

        info.* = std.mem.zeroes(vst3.ParameterInfo);
        info.id = gain_parameter.id;
        copyAsciiZ(&info.title, "Gain");
        copyAsciiZ(&info.short_title, "Gain");
        copyAsciiZ(&info.units, gain_parameter.unit);
        info.default_normalized_value = gain_parameter.default_normalized;
        info.flags = .{ .can_automate = true };
        return .result_ok;
    }

    fn getParamStringByValue(
        this_interface: *anyopaque,
        id: vst3.ParamID,
        value_normalized: vst3.ParamValue,
        string: *vst3.String128,
    ) callconv(plugin_api) vst3.TResult {
        if (id != gain_parameter.id) return .invalid_argument;

        var buf: [32]u8 = undefined;
        const db = normalizedParamToPlain(this_interface, id, value_normalized);
        const display_db = if (@abs(db) < 0.05) 0.0 else db;
        const text = std.fmt.bufPrint(&buf, "{d:.1}", .{display_db}) catch return .invalid_argument;
        copyAsciiZ(string, text);
        return .result_ok;
    }

    fn getParamValueByString(
        this_interface: *anyopaque,
        id: vst3.ParamID,
        string: ?[*:0]vst3.TChar,
        value_normalized: *vst3.ParamValue,
    ) callconv(plugin_api) vst3.TResult {
        if (id != gain_parameter.id) return .invalid_argument;

        const chars = string orelse return .invalid_argument;
        var buf: [128]u8 = undefined;
        var len: usize = 0;
        while (len < buf.len and chars[len] != 0) : (len += 1) {
            if (chars[len] > 127) return .invalid_argument;
            buf[len] = @intCast(chars[len]);
        }
        if (len == buf.len) return .invalid_argument;

        var text = std.mem.trim(u8, buf[0..len], &std.ascii.whitespace);
        if (std.mem.cutSuffix(u8, text, gain_parameter.unit)) |number| {
            text = std.mem.trimEnd(u8, number, &std.ascii.whitespace);
        }

        const db = std.fmt.parseFloat(f64, text) catch return .invalid_argument;
        if (!(db >= gain_parameter.min_db and db <= gain_parameter.max_db)) return .invalid_argument;

        value_normalized.* = plainParamToNormalized(this_interface, id, db);
        return .result_ok;
    }

    fn normalizedParamToPlain(
        this_interface: *anyopaque,
        id: vst3.ParamID,
        value_normalized: vst3.ParamValue,
    ) callconv(plugin_api) vst3.ParamValue {
        _ = this_interface;
        return if (id == gain_parameter.id) gain_parameter.toDb(value_normalized) else 0;
    }

    fn plainParamToNormalized(
        this_interface: *anyopaque,
        id: vst3.ParamID,
        plain_value: vst3.ParamValue,
    ) callconv(plugin_api) vst3.ParamValue {
        _ = this_interface;
        return if (id == gain_parameter.id) gain_parameter.fromDb(plain_value) else 0;
    }

    fn getParamNormalized(this_interface: *anyopaque, id: vst3.ParamID) callconv(plugin_api) vst3.ParamValue {
        return if (id == gain_parameter.id) f_unknown.owner(this_interface).displayed else 0;
    }

    fn setParamNormalized(
        this_interface: *anyopaque,
        id: vst3.ParamID,
        value: vst3.ParamValue,
    ) callconv(plugin_api) vst3.TResult {
        if (id != gain_parameter.id) return .invalid_argument;
        f_unknown.owner(this_interface).displayed = value;
        return .result_ok;
    }

    fn setComponentHandler(this_interface: *anyopaque, handler: ?*vst3.IComponentHandler) callconv(plugin_api) vst3.TResult {
        _ = this_interface;
        _ = handler;
        return .result_ok;
    }

    fn createView(this_interface: *anyopaque, name: ?vst3.FIDString) callconv(plugin_api) ?*vst3.IPlugView {
        _ = this_interface;
        _ = name;
        return null;
    }
};

fn matches(actual: *const vst3.TUID, expected: *const vst3.TUID) bool {
    return std.mem.eql(u8, actual, expected);
}

fn copyAsciiZ(dest: anytype, text: []const u8) void {
    const n = @min(dest.len - 1, text.len);
    for (dest[0..n], text[0..n]) |*unit, byte| unit.* = @intCast(byte);
    dest[n] = 0;
}
