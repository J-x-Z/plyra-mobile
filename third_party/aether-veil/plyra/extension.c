// SPDX-License-Identifier: MIT
// J-x-Z · adapted for Aether Veil from plyra-mobile's Godot field binding.
// Signed channels travel in an unmodified Color. Godot 4.7 / 4.8 ABI.
#include <gdextension_interface.h>
#include <stddef.h>
#include "av_field.h"
static GDExtensionInterfaceGetProcAddress api;
static GDExtensionVariantFromTypeConstructorFunc color;
static GDExtensionTypeFromVariantConstructorFunc number, integer;
static GDExtensionInterfaceVariantGetType type;
static GDExtensionInterfaceVariantNewNil nil;
static uintptr_t field_name;
static GDExtensionVariantFromTypeConstructorFunc scalar;
static void chime_call(void *data,GDExtensionClassInstancePtr self,
        const GDExtensionConstVariantPtr *args,GDExtensionInt count,
        GDExtensionVariantPtr ret,GDExtensionCallError *error){
    (void)data;(void)self;
    *error=(GDExtensionCallError){0};
    if(count!=1){
        error->error=count==0?GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS:GDEXTENSION_CALL_ERROR_TOO_MANY_ARGUMENTS;
        error->expected=1;nil(ret);return;
    }
    if(type(args[0])!=GDEXTENSION_VARIANT_TYPE_FLOAT){
        error->error=GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT;
        error->expected=GDEXTENSION_VARIANT_TYPE_FLOAT;nil(ret);return;
    }
    double seconds;
    number(&seconds,(GDExtensionVariantPtr)args[0]);
    double sample=av_time_effect(seconds);
    scalar(ret,&sample);
}
static void chime_typed(void *data,GDExtensionClassInstancePtr self,
        const GDExtensionConstTypePtr *args,GDExtensionTypePtr ret){
    (void)data;(void)self;
    *(double *)ret=av_time_effect(*(const double*)args[0]);
}

static void invoke(void *data, GDExtensionClassInstancePtr self,
        const GDExtensionConstVariantPtr *args, GDExtensionInt count,
        GDExtensionVariantPtr ret, GDExtensionCallError *error) {
    (void)data; (void)self;
    *error = (GDExtensionCallError){0};
    if (count != 3) {
        error->error = count < 3 ? GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS : GDEXTENSION_CALL_ERROR_TOO_MANY_ARGUMENTS;
        error->expected = 3;
    } else {
        for (int i = 0; i < 3; ++i) {
            GDExtensionVariantType expected = i == 0 ? GDEXTENSION_VARIANT_TYPE_FLOAT : GDEXTENSION_VARIANT_TYPE_INT;
            if (type(args[i]) != expected) {
                error->error = GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT;
                error->argument = i;
                error->expected = expected;
                nil(ret);
                return;
            }
        }
        double t;
        int64_t scene, band;
        float result[4];
        number(&t, (GDExtensionVariantPtr)args[0]);
        integer(&scene, (GDExtensionVariantPtr)args[1]);
        integer(&band, (GDExtensionVariantPtr)args[2]);
        if (av_sample_band(t, scene, band, result) == 0) {
            color(ret, result);
            return;
        }
    }
    nil(ret);
}

static void typed(void *data, GDExtensionClassInstancePtr self,
        const GDExtensionConstTypePtr *args, GDExtensionTypePtr ret) {
    (void)data; (void)self;
    float *channels = ret;
    if (av_sample_band(*(const double *)args[0], *(const int64_t *)args[1],
                          *(const int64_t *)args[2], channels) != 0)
        for (int n = 0; n < 4; ++n) channels[n] = 0;
}

static void unused(void *data, GDExtensionClassInstancePtr value) {
    (void)data; (void)value;
}

#define GD(name, key) ((GDExtensionInterface##name)(void *)api(key))
#include "strokes.h"
static void initialize(void *lib, GDExtensionInitializationLevel level) {
    if (level != GDEXTENSION_INITIALIZATION_SCENE) return;
    GDExtensionInterfaceStringNameNewWithLatin1Chars name =
        GD(StringNameNewWithLatin1Chars,"string_name_new_with_latin1_chars");
    GDExtensionInterfaceVariantGetPtrDestructor destroy =
        GD(VariantGetPtrDestructor,"variant_get_ptr_destructor");
    uintptr_t parent, method, parameter, scene, band, empty, hint;
    name(&field_name, "AetherVeilField", 0);
    name(&parent, "RefCounted", 0);
    name(&method, "sample_band", 0);
    name(&parameter, "seconds", 0);
    name(&scene, "scene", 0);
    name(&band, "band", 0);
    name(&empty, "", 0);
    GD(StringNewWithLatin1Chars,"string_new_with_latin1_chars")(&hint, "");
    GDExtensionClassCreationInfo6 def = {.is_abstract=1, .is_exposed=1, .free_instance_func=unused};
    GD(ClassdbRegisterExtensionClass6,"classdb_register_extension_class6")(lib, &field_name, &parent, &def);
    GDExtensionPropertyInfo input[] = {
        {GDEXTENSION_VARIANT_TYPE_FLOAT, &parameter, &empty, 0, &hint, 6},
        {GDEXTENSION_VARIANT_TYPE_INT, &scene, &empty, 0, &hint, 6},
        {GDEXTENSION_VARIANT_TYPE_INT, &band, &empty, 0, &hint, 6}
    };
    GDExtensionPropertyInfo output = {GDEXTENSION_VARIANT_TYPE_COLOR, &empty, &empty, 0, &hint, 6};
    GDExtensionClassMethodArgumentMetadata meta[] = {
        GDEXTENSION_METHOD_ARGUMENT_METADATA_REAL_IS_DOUBLE,
        GDEXTENSION_METHOD_ARGUMENT_METADATA_INT_IS_INT64,
        GDEXTENSION_METHOD_ARGUMENT_METADATA_INT_IS_INT64
    };
    GDExtensionClassMethodInfo fn = {
        .name=&method, .call_func=invoke, .ptrcall_func=typed,
        .method_flags=GDEXTENSION_METHOD_FLAG_NORMAL | GDEXTENSION_METHOD_FLAG_STATIC,
        .has_return_value=1, .return_value_info=&output,
        .argument_count=3, .arguments_info=input, .arguments_metadata=meta
    };
    GD(ClassdbRegisterExtensionClassMethod,"classdb_register_extension_class_method")(lib, &field_name, &fn);
    register_strokes(lib, fn);
    uintptr_t clock_name;
    name(&clock_name,"time_effect",0);
    output.type=GDEXTENSION_VARIANT_TYPE_FLOAT;
    fn.name=&clock_name;
    fn.return_value_metadata=GDEXTENSION_METHOD_ARGUMENT_METADATA_REAL_IS_DOUBLE;
    fn.argument_count=1;
    fn.call_func=chime_call;fn.ptrcall_func=chime_typed;
    GD(ClassdbRegisterExtensionClassMethod,"classdb_register_extension_class_method")(lib,&field_name,&fn);
    GDExtensionPtrDestructor drop = destroy(GDEXTENSION_VARIANT_TYPE_STRING_NAME);
    drop(&clock_name);drop(&parent); drop(&method); drop(&parameter); drop(&empty);
    drop(&scene); drop(&band);
    destroy(GDEXTENSION_VARIANT_TYPE_STRING)(&hint);
}

static void deinitialize(void *lib, GDExtensionInitializationLevel level) {
    if (level != GDEXTENSION_INITIALIZATION_SCENE) return;
    GD(ClassdbUnregisterExtensionClass,"classdb_unregister_extension_class")(lib, &field_name);
    GD(VariantGetPtrDestructor,"variant_get_ptr_destructor")(GDEXTENSION_VARIANT_TYPE_STRING_NAME)(&field_name);
}

AV_API GDExtensionBool aether_veil_init(GDExtensionInterfaceGetProcAddress get,
        GDExtensionClassLibraryPtr lib, GDExtensionInitialization *init) {
    api = get;
    if (!api("classdb_register_extension_class6")) return 0;
    type = GD(VariantGetType,"variant_get_type");
    nil = GD(VariantNewNil,"variant_new_nil");
    number = GD(GetVariantToTypeConstructor,"get_variant_to_type_constructor")(GDEXTENSION_VARIANT_TYPE_FLOAT);
    integer = GD(GetVariantToTypeConstructor,"get_variant_to_type_constructor")(GDEXTENSION_VARIANT_TYPE_INT);
    scalar = GD(GetVariantFromTypeConstructor,"get_variant_from_type_constructor")(GDEXTENSION_VARIANT_TYPE_FLOAT);
    color = GD(GetVariantFromTypeConstructor,"get_variant_from_type_constructor")(GDEXTENSION_VARIANT_TYPE_COLOR);
    *init = (GDExtensionInitialization){GDEXTENSION_INITIALIZATION_SCENE, lib, initialize, deinitialize};
    return 1;
}
