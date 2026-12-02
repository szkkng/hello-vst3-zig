const std = @import("std");
const builtin = @import("builtin");
const c = @import("vst3");

comptime {
    switch (builtin.os.tag) {
        .macos => _ = @import("macos.zig"),
        .linux => _ = @import("linux.zig"),
        .windows => {},
        else => @compileError("unsupported VST3 platform"),
    }
}

const plugin_api: std.lang.CallingConvention = if (builtin.os.tag == .windows) .winapi else .c;

export fn GetPluginFactory() callconv(plugin_api) *c.Steinberg_IPluginFactory {
    return @ptrCast(&factory.interface);
}

const factory = struct {
    const vendor = "Kengo";
    const class_name = "Hello Gain";
    const class_category = "Audio Module Class";

    const gain_cid: c.Steinberg_TUID = blk: {
        const field_endian: std.lang.Endian = if (c.SMTG_COM_COMPATIBLE != 0) .little else .big;
        var bytes: [16]u8 = undefined;
        std.mem.writeInt(u32, bytes[0..4], 0x53e3448f, field_endian);
        std.mem.writeInt(u16, bytes[4..6], 0x16d7, field_endian);
        std.mem.writeInt(u16, bytes[6..8], 0x4e86, field_endian);
        std.mem.writeInt(u64, bytes[8..16], 0x942ae2895671cf7b, .big);
        break :blk @bitCast(bytes);
    };

    var interface: c.Steinberg_IPluginFactory2 = .{ .lpVtbl = &vtable };

    var vtable: c.Steinberg_IPluginFactory2Vtbl = .{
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
        thisInterface: ?*anyopaque,
        iid: [*c]const c_char,
        obj: [*c]?*anyopaque,
    ) callconv(plugin_api) c.Steinberg_tresult {
        obj.* = null;

        if (!matches(iid, &c.Steinberg_FUnknown_iid) and
            !matches(iid, &c.Steinberg_IPluginFactory_iid) and
            !matches(iid, &c.Steinberg_IPluginFactory2_iid)) return c.Steinberg_kNoInterface;

        obj.* = thisInterface;
        _ = addRef(thisInterface);
        return c.Steinberg_kResultOk;
    }

    // Match the SDK's static factory (pluginfactory_constexpr.h), where NonDestroyable returns 1000.
    fn addRef(thisInterface: ?*anyopaque) callconv(plugin_api) c.Steinberg_uint32 {
        _ = thisInterface;
        return 1000;
    }

    fn release(thisInterface: ?*anyopaque) callconv(plugin_api) c.Steinberg_uint32 {
        _ = thisInterface;
        return 1000;
    }

    fn getFactoryInfo(thisInterface: ?*anyopaque, info: [*c]c.Steinberg_PFactoryInfo) callconv(plugin_api) c.Steinberg_tresult {
        _ = thisInterface;

        info.* = std.mem.zeroes(c.Steinberg_PFactoryInfo);
        copyAsciiZ(&info.*.vendor, vendor);
        info.*.flags = c.Steinberg_PFactoryInfo_FactoryFlags_kUnicode;
        return c.Steinberg_kResultOk;
    }

    fn countClasses(thisInterface: ?*anyopaque) callconv(plugin_api) c.Steinberg_int32 {
        _ = thisInterface;
        return 1;
    }

    fn getClassInfo(
        thisInterface: ?*anyopaque,
        index: c.Steinberg_int32,
        info: [*c]c.Steinberg_PClassInfo,
    ) callconv(plugin_api) c.Steinberg_tresult {
        _ = thisInterface;
        if (index != 0) return c.Steinberg_kInvalidArgument;

        info.* = std.mem.zeroes(c.Steinberg_PClassInfo);
        info.*.cid = gain_cid;
        info.*.cardinality = c.Steinberg_PClassInfo_ClassCardinality_kManyInstances;
        copyAsciiZ(&info.*.category, class_category);
        copyAsciiZ(&info.*.name, class_name);
        return c.Steinberg_kResultOk;
    }

    fn getClassInfo2(
        thisInterface: ?*anyopaque,
        index: c.Steinberg_int32,
        info: [*c]c.Steinberg_PClassInfo2,
    ) callconv(plugin_api) c.Steinberg_tresult {
        _ = thisInterface;
        if (index != 0) return c.Steinberg_kInvalidArgument;

        info.* = std.mem.zeroes(c.Steinberg_PClassInfo2);
        info.*.cid = gain_cid;
        info.*.cardinality = c.Steinberg_PClassInfo_ClassCardinality_kManyInstances;
        copyAsciiZ(&info.*.category, class_category);
        copyAsciiZ(&info.*.name, class_name);
        copyAsciiZ(&info.*.subCategories, "Fx");
        copyAsciiZ(&info.*.vendor, vendor);
        copyAsciiZ(&info.*.version, "1.0.0");
        copyAsciiZ(&info.*.sdkVersion, @ptrCast(std.mem.span(c.Steinberg_Vst_SDKVersionString)));
        return c.Steinberg_kResultOk;
    }

    fn createInstance(
        thisInterface: ?*anyopaque,
        cid: c.Steinberg_FIDString,
        iid: c.Steinberg_FIDString,
        obj: [*c]?*anyopaque,
    ) callconv(plugin_api) c.Steinberg_tresult {
        _ = thisInterface;
        obj.* = null;
        if (!matches(cid, &gain_cid)) return c.Steinberg_kNoInterface;

        const gain = std.heap.page_allocator.create(Gain) catch return c.Steinberg_kOutOfMemory;
        gain.* = .{};
        defer _ = component.f_unknown.release(&gain.component);
        return component.f_unknown.queryInterface(&gain.component, iid, obj);
    }
};

const gain_parameter = struct {
    const id: c.Steinberg_Vst_ParamID = 102;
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
    component: c.Steinberg_Vst_IComponent = .{ .lpVtbl = &component.vtable },
    processor: c.Steinberg_Vst_IAudioProcessor = .{ .lpVtbl = &processor.vtable },
    controller: c.Steinberg_Vst_IEditController = .{ .lpVtbl = &controller.vtable },
    process_context_requirements: c.Steinberg_Vst_IProcessContextRequirements = .{ .lpVtbl = &process_context_requirements.vtable },

    applied: std.atomic.Value(f64) = .init(gain_parameter.default_normalized),
    displayed: f64 = gain_parameter.default_normalized,
    refs: std.atomic.Value(u32) = .init(1),

    fn supportsBus(media_type: c.Steinberg_Vst_MediaType, dir: c.Steinberg_Vst_BusDirection) bool {
        return media_type == c.Steinberg_Vst_MediaTypes_kAudio and
            (dir == c.Steinberg_Vst_BusDirections_kInput or dir == c.Steinberg_Vst_BusDirections_kOutput);
    }

    fn FUnknownImpl(comptime field: []const u8) type {
        return struct {
            fn owner(thisInterface: ?*anyopaque) *Gain {
                const iface: *@FieldType(Gain, field) = @ptrCast(@alignCast(thisInterface.?));
                return @alignCast(@fieldParentPtr(field, iface));
            }

            fn queryInterface(
                thisInterface: ?*anyopaque,
                iid: [*c]const c_char,
                obj: [*c]?*anyopaque,
            ) callconv(plugin_api) c.Steinberg_tresult {
                const gain = owner(thisInterface);
                obj.* = if (matches(iid, &c.Steinberg_FUnknown_iid) or
                    matches(iid, &c.Steinberg_IPluginBase_iid) or
                    matches(iid, &c.Steinberg_Vst_IComponent_iid))
                    &gain.component
                else if (matches(iid, &c.Steinberg_Vst_IAudioProcessor_iid))
                    &gain.processor
                else if (matches(iid, &c.Steinberg_Vst_IEditController_iid))
                    &gain.controller
                else if (matches(iid, &c.Steinberg_Vst_IProcessContextRequirements_iid))
                    &gain.process_context_requirements
                else
                    null;
                if (obj.* == null) return c.Steinberg_kNoInterface;

                _ = addRef(thisInterface);
                return c.Steinberg_kResultOk;
            }

            fn addRef(thisInterface: ?*anyopaque) callconv(plugin_api) c.Steinberg_uint32 {
                return owner(thisInterface).refs.fetchAdd(1, .monotonic) + 1;
            }

            fn release(thisInterface: ?*anyopaque) callconv(plugin_api) c.Steinberg_uint32 {
                const gain = owner(thisInterface);
                const remaining = gain.refs.fetchSub(1, .acq_rel) - 1;
                if (remaining == 0) std.heap.page_allocator.destroy(gain);
                return remaining;
            }
        };
    }
};

const plugin_base = struct {
    fn initialize(thisInterface: ?*anyopaque, context: [*c]c.Steinberg_FUnknown) callconv(plugin_api) c.Steinberg_tresult {
        _ = thisInterface;
        _ = context;
        return c.Steinberg_kResultOk;
    }

    fn terminate(thisInterface: ?*anyopaque) callconv(plugin_api) c.Steinberg_tresult {
        _ = thisInterface;
        return c.Steinberg_kResultOk;
    }
};

const component = struct {
    const f_unknown = Gain.FUnknownImpl("component");

    var vtable: c.Steinberg_Vst_IComponentVtbl = .{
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

    fn getControllerClassId(thisInterface: ?*anyopaque, classId: [*c]c_char) callconv(plugin_api) c.Steinberg_tresult {
        _ = thisInterface;
        _ = classId;
        return c.Steinberg_kNotImplemented;
    }

    fn setIoMode(thisInterface: ?*anyopaque, mode: c.Steinberg_Vst_IoMode) callconv(plugin_api) c.Steinberg_tresult {
        _ = thisInterface;
        _ = mode;
        return c.Steinberg_kResultOk;
    }

    fn getBusCount(
        thisInterface: ?*anyopaque,
        @"type": c.Steinberg_Vst_MediaType,
        dir: c.Steinberg_Vst_BusDirection,
    ) callconv(plugin_api) c.Steinberg_int32 {
        _ = thisInterface;
        return @intFromBool(Gain.supportsBus(@"type", dir));
    }

    fn getBusInfo(
        thisInterface: ?*anyopaque,
        @"type": c.Steinberg_Vst_MediaType,
        dir: c.Steinberg_Vst_BusDirection,
        index: c.Steinberg_int32,
        bus: [*c]c.Steinberg_Vst_BusInfo,
    ) callconv(plugin_api) c.Steinberg_tresult {
        _ = thisInterface;
        if (index != 0 or !Gain.supportsBus(@"type", dir)) return c.Steinberg_kInvalidArgument;

        bus.* = std.mem.zeroes(c.Steinberg_Vst_BusInfo);
        bus.*.mediaType = @"type";
        bus.*.direction = dir;
        bus.*.channelCount = 2;
        bus.*.busType = c.Steinberg_Vst_BusTypes_kMain;
        bus.*.flags = c.Steinberg_Vst_BusInfo_BusFlags_kDefaultActive;
        copyAsciiZ(&bus.*.name, if (dir == c.Steinberg_Vst_BusDirections_kInput) "Stereo In" else "Stereo Out");
        return c.Steinberg_kResultOk;
    }

    fn getRoutingInfo(
        thisInterface: ?*anyopaque,
        inInfo: [*c]c.Steinberg_Vst_RoutingInfo,
        outInfo: [*c]c.Steinberg_Vst_RoutingInfo,
    ) callconv(plugin_api) c.Steinberg_tresult {
        _ = thisInterface;
        _ = inInfo;
        _ = outInfo;
        return c.Steinberg_kNotImplemented;
    }

    fn activateBus(
        thisInterface: ?*anyopaque,
        @"type": c.Steinberg_Vst_MediaType,
        dir: c.Steinberg_Vst_BusDirection,
        index: c.Steinberg_int32,
        state: c.Steinberg_TBool,
    ) callconv(plugin_api) c.Steinberg_tresult {
        _ = thisInterface;
        _ = state;
        if (index != 0 or !Gain.supportsBus(@"type", dir)) return c.Steinberg_kInvalidArgument;
        return c.Steinberg_kResultOk;
    }

    fn setActive(thisInterface: ?*anyopaque, state: c.Steinberg_TBool) callconv(plugin_api) c.Steinberg_tresult {
        _ = thisInterface;
        _ = state;
        return c.Steinberg_kResultOk;
    }

    fn setState(thisInterface: ?*anyopaque, state: [*c]c.Steinberg_IBStream) callconv(plugin_api) c.Steinberg_tresult {
        var normalized: f64 = undefined;
        var num_read: i32 = 0;
        if (state.*.lpVtbl.*.read.?(state, &normalized, @sizeOf(f64), &num_read) != c.Steinberg_kResultOk or
            num_read != @sizeOf(f64)) return c.Steinberg_kResultFalse;

        const gain = f_unknown.owner(thisInterface);
        gain.applied.store(normalized, .monotonic);
        gain.displayed = normalized;
        return c.Steinberg_kResultOk;
    }

    fn getState(thisInterface: ?*anyopaque, state: [*c]c.Steinberg_IBStream) callconv(plugin_api) c.Steinberg_tresult {
        var normalized: f64 = f_unknown.owner(thisInterface).applied.load(.monotonic);
        var num_written: i32 = 0;
        if (state.*.lpVtbl.*.write.?(state, &normalized, @sizeOf(f64), &num_written) != c.Steinberg_kResultOk or
            num_written != @sizeOf(f64)) return c.Steinberg_kResultFalse;
        return c.Steinberg_kResultOk;
    }
};

const processor = struct {
    const f_unknown = Gain.FUnknownImpl("processor");

    var vtable: c.Steinberg_Vst_IAudioProcessorVtbl = .{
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
        thisInterface: ?*anyopaque,
        inputs: [*c]c.Steinberg_Vst_SpeakerArrangement,
        numIns: c.Steinberg_int32,
        outputs: [*c]c.Steinberg_Vst_SpeakerArrangement,
        numOuts: c.Steinberg_int32,
    ) callconv(plugin_api) c.Steinberg_tresult {
        _ = thisInterface;
        if (numIns != 1 or numOuts != 1) return c.Steinberg_kResultFalse;

        return if (inputs[0] == c.Steinberg_Vst_SpeakerArr_kStereo and outputs[0] == c.Steinberg_Vst_SpeakerArr_kStereo)
            c.Steinberg_kResultOk
        else
            c.Steinberg_kResultFalse;
    }

    fn getBusArrangement(
        thisInterface: ?*anyopaque,
        dir: c.Steinberg_Vst_BusDirection,
        index: c.Steinberg_int32,
        arr: [*c]c.Steinberg_Vst_SpeakerArrangement,
    ) callconv(plugin_api) c.Steinberg_tresult {
        _ = thisInterface;
        if (index != 0 or !Gain.supportsBus(c.Steinberg_Vst_MediaTypes_kAudio, dir))
            return c.Steinberg_kInvalidArgument;

        arr.* = c.Steinberg_Vst_SpeakerArr_kStereo;
        return c.Steinberg_kResultOk;
    }

    fn canProcessSampleSize(
        thisInterface: ?*anyopaque,
        symbolicSampleSize: c.Steinberg_int32,
    ) callconv(plugin_api) c.Steinberg_tresult {
        _ = thisInterface;
        return if (symbolicSampleSize == c.Steinberg_Vst_SymbolicSampleSizes_kSample32)
            c.Steinberg_kResultOk
        else
            c.Steinberg_kResultFalse;
    }

    fn getLatencySamples(thisInterface: ?*anyopaque) callconv(plugin_api) c.Steinberg_uint32 {
        _ = thisInterface;
        return 0;
    }

    fn setupProcessing(
        thisInterface: ?*anyopaque,
        setup: [*c]c.Steinberg_Vst_ProcessSetup,
    ) callconv(plugin_api) c.Steinberg_tresult {
        return canProcessSampleSize(thisInterface, setup.*.symbolicSampleSize);
    }

    fn setProcessing(thisInterface: ?*anyopaque, state: c.Steinberg_TBool) callconv(plugin_api) c.Steinberg_tresult {
        _ = thisInterface;
        _ = state;
        return c.Steinberg_kResultOk;
    }

    fn process(thisInterface: ?*anyopaque, data: [*c]c.Steinberg_Vst_ProcessData) callconv(plugin_api) c.Steinberg_tresult {
        const gain = f_unknown.owner(thisInterface);
        if (lastGainValue(data.*.inputParameterChanges)) |normalized| {
            gain.applied.store(normalized, .monotonic);
        }

        if (data.*.numSamples == 0 or data.*.numInputs == 0 or data.*.numOutputs == 0) return c.Steinberg_kResultOk;
        const input = &data.*.inputs[0];
        const output = &data.*.outputs[0];
        if (input.numChannels != 2 or output.numChannels != 2) return c.Steinberg_kResultOk;

        const amplitude = gain_parameter.toAmplitude(gain.applied.load(.monotonic));
        const num_samples: usize = @intCast(data.*.numSamples);
        const ins = input.unnamed_0.Steinberg_Vst_AudioBusBuffers_channelBuffers32;
        const outs = output.unnamed_0.Steinberg_Vst_AudioBusBuffers_channelBuffers32;
        for (0..2) |ch| {
            for (outs[ch][0..num_samples], ins[ch][0..num_samples]) |*out, in| out.* = in * amplitude;
        }
        output.silenceFlags = input.silenceFlags;
        return c.Steinberg_kResultOk;
    }

    fn lastGainValue(changes: [*c]c.Steinberg_Vst_IParameterChanges) ?f64 {
        if (changes == null) return null;

        const count = changes.*.lpVtbl.*.getParameterCount.?(changes);
        var i: i32 = 0;
        while (i < count) : (i += 1) {
            const queue = changes.*.lpVtbl.*.getParameterData.?(changes, i) orelse continue;
            if (queue.*.lpVtbl.*.getParameterId.?(queue) != gain_parameter.id) continue;

            const points = queue.*.lpVtbl.*.getPointCount.?(queue);
            if (points <= 0) return null;
            var offset: i32 = 0;
            var value: f64 = 0;
            if (queue.*.lpVtbl.*.getPoint.?(queue, points - 1, &offset, &value) != c.Steinberg_kResultOk) return null;
            return value;
        }
        return null;
    }

    fn getTailSamples(thisInterface: ?*anyopaque) callconv(plugin_api) c.Steinberg_uint32 {
        _ = thisInterface;
        return 0;
    }
};

const process_context_requirements = struct {
    const f_unknown = Gain.FUnknownImpl("process_context_requirements");

    var vtable: c.Steinberg_Vst_IProcessContextRequirementsVtbl = .{
        .queryInterface = f_unknown.queryInterface,
        .addRef = f_unknown.addRef,
        .release = f_unknown.release,

        .getProcessContextRequirements = getProcessContextRequirements,
    };

    fn getProcessContextRequirements(thisInterface: ?*anyopaque) callconv(plugin_api) c.Steinberg_uint32 {
        _ = thisInterface;
        return 0;
    }
};

const controller = struct {
    const f_unknown = Gain.FUnknownImpl("controller");

    var vtable: c.Steinberg_Vst_IEditControllerVtbl = .{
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

    fn setComponentState(thisInterface: ?*anyopaque, state: [*c]c.Steinberg_IBStream) callconv(plugin_api) c.Steinberg_tresult {
        _ = thisInterface;
        _ = state;
        return c.Steinberg_kResultOk;
    }

    fn setState(thisInterface: ?*anyopaque, state: [*c]c.Steinberg_IBStream) callconv(plugin_api) c.Steinberg_tresult {
        _ = thisInterface;
        _ = state;
        return c.Steinberg_kNotImplemented;
    }

    fn getState(thisInterface: ?*anyopaque, state: [*c]c.Steinberg_IBStream) callconv(plugin_api) c.Steinberg_tresult {
        _ = thisInterface;
        _ = state;
        return c.Steinberg_kNotImplemented;
    }

    fn getParameterCount(thisInterface: ?*anyopaque) callconv(plugin_api) c.Steinberg_int32 {
        _ = thisInterface;
        return 1;
    }

    fn getParameterInfo(
        thisInterface: ?*anyopaque,
        paramIndex: c.Steinberg_int32,
        info: [*c]c.Steinberg_Vst_ParameterInfo,
    ) callconv(plugin_api) c.Steinberg_tresult {
        _ = thisInterface;
        if (paramIndex != 0) return c.Steinberg_kInvalidArgument;

        info.* = std.mem.zeroes(c.Steinberg_Vst_ParameterInfo);
        info.*.id = gain_parameter.id;
        copyAsciiZ(&info.*.title, "Gain");
        copyAsciiZ(&info.*.shortTitle, "Gain");
        copyAsciiZ(&info.*.units, gain_parameter.unit);
        info.*.defaultNormalizedValue = gain_parameter.default_normalized;
        info.*.flags = c.Steinberg_Vst_ParameterInfo_ParameterFlags_kCanAutomate;
        return c.Steinberg_kResultOk;
    }

    fn getParamStringByValue(
        thisInterface: ?*anyopaque,
        id: c.Steinberg_Vst_ParamID,
        valueNormalized: c.Steinberg_Vst_ParamValue,
        string: [*c]c.Steinberg_Vst_TChar,
    ) callconv(plugin_api) c.Steinberg_tresult {
        if (id != gain_parameter.id) return c.Steinberg_kInvalidArgument;

        var buf: [32]u8 = undefined;
        const db = normalizedParamToPlain(thisInterface, id, valueNormalized);
        const display_db = if (@abs(db) < 0.05) 0.0 else db;
        const text = std.fmt.bufPrint(&buf, "{d:.1}", .{display_db}) catch return c.Steinberg_kInvalidArgument;
        copyAsciiZ(string[0..128], text);
        return c.Steinberg_kResultOk;
    }

    fn getParamValueByString(
        thisInterface: ?*anyopaque,
        id: c.Steinberg_Vst_ParamID,
        string: [*c]c.Steinberg_Vst_TChar,
        valueNormalized: [*c]c.Steinberg_Vst_ParamValue,
    ) callconv(plugin_api) c.Steinberg_tresult {
        if (id != gain_parameter.id) return c.Steinberg_kInvalidArgument;

        var buf: [128]u8 = undefined;
        var len: usize = 0;
        while (len < buf.len and string[len] != 0) : (len += 1) {
            if (string[len] < 0 or string[len] > 127) return c.Steinberg_kInvalidArgument;
            buf[len] = @intCast(string[len]);
        }
        if (len == buf.len) return c.Steinberg_kInvalidArgument;

        var text = std.mem.trim(u8, buf[0..len], &std.ascii.whitespace);
        if (std.mem.cutSuffix(u8, text, gain_parameter.unit)) |number| {
            text = std.mem.trimEnd(u8, number, &std.ascii.whitespace);
        }

        const db = std.fmt.parseFloat(f64, text) catch return c.Steinberg_kInvalidArgument;
        if (!(db >= gain_parameter.min_db and db <= gain_parameter.max_db)) return c.Steinberg_kInvalidArgument;

        valueNormalized.* = plainParamToNormalized(thisInterface, id, db);
        return c.Steinberg_kResultOk;
    }

    fn normalizedParamToPlain(
        thisInterface: ?*anyopaque,
        id: c.Steinberg_Vst_ParamID,
        valueNormalized: c.Steinberg_Vst_ParamValue,
    ) callconv(plugin_api) c.Steinberg_Vst_ParamValue {
        _ = thisInterface;
        return if (id == gain_parameter.id) gain_parameter.toDb(valueNormalized) else 0;
    }

    fn plainParamToNormalized(
        thisInterface: ?*anyopaque,
        id: c.Steinberg_Vst_ParamID,
        plainValue: c.Steinberg_Vst_ParamValue,
    ) callconv(plugin_api) c.Steinberg_Vst_ParamValue {
        _ = thisInterface;
        return if (id == gain_parameter.id) gain_parameter.fromDb(plainValue) else 0;
    }

    fn getParamNormalized(thisInterface: ?*anyopaque, id: c.Steinberg_Vst_ParamID) callconv(plugin_api) c.Steinberg_Vst_ParamValue {
        return if (id == gain_parameter.id) f_unknown.owner(thisInterface).displayed else 0;
    }

    fn setParamNormalized(
        thisInterface: ?*anyopaque,
        id: c.Steinberg_Vst_ParamID,
        value: c.Steinberg_Vst_ParamValue,
    ) callconv(plugin_api) c.Steinberg_tresult {
        if (id != gain_parameter.id) return c.Steinberg_kInvalidArgument;
        f_unknown.owner(thisInterface).displayed = value;
        return c.Steinberg_kResultOk;
    }

    fn setComponentHandler(thisInterface: ?*anyopaque, handler: [*c]c.Steinberg_Vst_IComponentHandler) callconv(plugin_api) c.Steinberg_tresult {
        _ = thisInterface;
        _ = handler;
        return c.Steinberg_kResultOk;
    }

    fn createView(thisInterface: ?*anyopaque, name: c.Steinberg_FIDString) callconv(plugin_api) [*c]c.Steinberg_IPlugView {
        _ = thisInterface;
        _ = name;
        return null;
    }
};

fn matches(actual: [*c]const c_char, expected: *const c.Steinberg_TUID) bool {
    return std.mem.eql(c_char, actual[0..expected.len], expected);
}

fn copyAsciiZ(dest: anytype, text: []const u8) void {
    const n = @min(dest.len - 1, text.len);
    for (dest[0..n], text[0..n]) |*unit, byte| unit.* = @intCast(byte);
    dest[n] = 0;
}
