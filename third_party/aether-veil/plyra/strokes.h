// SPDX-License-Identifier: MIT
// Adapt the original Proteus engraver to Godot's MultiMesh TRANSFORM_2D
// rows plus INSTANCE_CUSTOM. No texture readback or per-stroke script calls.
#include "../shared/engrave.h"
#include <stdlib.h>

#define FLOAT_LIST GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY
static GDExtensionPtrBuiltInMethod resize_list;
static GDExtensionInterfacePackedFloat32ArrayOperatorIndex first_float;

static void pack_strokes(double seconds, int64_t w, int64_t h, GDExtensionTypePtr array) {
    float q[80];
    if (w < 1 || h < 1 || w > 8192 || h > 8192 || av_sample_frame(seconds, 13, q)) return;
    AVStroke *lines = malloc(AVCAP * sizeof(*lines));
    if (!lines) return;
    int count = engrave(lines, 13, w, h, q);
    int64_t length = (int64_t)count * 12, error = -1;
    GDExtensionConstTypePtr args[] = { &length };
    resize_list(array, args, &error, 1);
    float *v = !error && count ? first_float(array, 0) : NULL;
    if (v) for (int i = 0; i < count; i++, v += 12) {
        const AVStroke s = lines[i];
        float x = s.x1 - s.x0, y = s.y1 - s.y0, len = sqrtf(x*x + y*y);
        if (len > .0001f) { x /= len; y /= len; } else { x = 1; y = 0; }
        float width = fmaxf(.49f, s.width * .58f);
        float gain = fminf(1.f, s.width * .68f / width);
        float radius = 2.85f * width, span = len * .5f + radius;
        v[0] = span*x; v[1] = -radius*y; v[2] = 0; v[3] = (s.x0+s.x1)*.5f;
        v[4] = span*y; v[5] =  radius*x; v[6] = 0; v[7] = (s.y0+s.y1)*.5f;
        v[8] = s.r * gain; v[9] = s.g * gain; v[10] = s.b * gain;
        v[11] = len * .5f / radius;
    }
    free(lines);
}

static void draw_typed(void *data, GDExtensionClassInstancePtr self,
        const GDExtensionConstTypePtr *args, GDExtensionTypePtr ret) {
    (void)data; (void)self;
    pack_strokes(*(const double *)args[0], *(const int64_t *)args[1], *(const int64_t *)args[2], ret);
}
static void draw_call(void *data, GDExtensionClassInstancePtr self,
        const GDExtensionConstVariantPtr *args, GDExtensionInt count,
        GDExtensionVariantPtr ret, GDExtensionCallError *error) {
    (void)data; (void)self;
    *error = (GDExtensionCallError){0};
    if (count != 3) {
        error->error = count < 3 ? GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS : GDEXTENSION_CALL_ERROR_TOO_MANY_ARGUMENTS;
        error->expected = 3;
        nil(ret); return;
    }
    for (int i = 0; i < 3; i++) {
        GDExtensionVariantType want = i ? GDEXTENSION_VARIANT_TYPE_INT : GDEXTENSION_VARIANT_TYPE_FLOAT;
        if (type(args[i]) != want) {
            error->error = GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT;
            error->expected = want; error->argument = i;
            nil(ret); return;
        }
    }
    double seconds;
    int64_t width, height;
    number(&seconds, (GDExtensionVariantPtr)args[0]);
    integer(&width, (GDExtensionVariantPtr)args[1]);
    integer(&height, (GDExtensionVariantPtr)args[2]);
    uintptr_t array[2];
    GD(VariantGetPtrConstructor,"variant_get_ptr_constructor")(FLOAT_LIST, 0)(array, NULL);
    pack_strokes(seconds, width, height, array);
    GD(GetVariantFromTypeConstructor,"get_variant_from_type_constructor")(FLOAT_LIST)(ret, array);
    GD(VariantGetPtrDestructor,"variant_get_ptr_destructor")(FLOAT_LIST)(array);
}

static void register_strokes(void *lib, GDExtensionClassMethodInfo fn) {
    GDExtensionInterfaceStringNameNewWithLatin1Chars name =
        GD(StringNameNewWithLatin1Chars, "string_name_new_with_latin1_chars");
    GDExtensionPtrDestructor drop =
        GD(VariantGetPtrDestructor,"variant_get_ptr_destructor")(GDEXTENSION_VARIANT_TYPE_STRING_NAME);
    uintptr_t resize, method, width, height;
    name(&resize, "resize", 0);
    // PackedFloat32Array.resize(int) -> int, Godot 4.8 extension_api.json.
    resize_list = GD(VariantGetPtrBuiltinMethod,"variant_get_ptr_builtin_method")(FLOAT_LIST, &resize, 848867239);
    first_float = GD(PackedFloat32ArrayOperatorIndex,"packed_float32_array_operator_index");
    drop(&resize);
    if (!resize_list || !first_float) return;
    name(&method, "sample_strokes", 0); name(&width, "width", 0); name(&height, "height", 0);
    fn.name = &method; fn.call_func = draw_call; fn.ptrcall_func = draw_typed;
    GDExtensionPropertyInfo output = *fn.return_value_info;
    GDExtensionPropertyInfo input[] = {fn.arguments_info[0], fn.arguments_info[1], fn.arguments_info[2]};
    fn.return_value_info = &output; fn.arguments_info = input;
    output.type = FLOAT_LIST;
    input[1].name = &width; input[2].name = &height;
    GD(ClassdbRegisterExtensionClassMethod,"classdb_register_extension_class_method")(lib, &field_name, &fn);
    drop(&height); drop(&width); drop(&method);
}
