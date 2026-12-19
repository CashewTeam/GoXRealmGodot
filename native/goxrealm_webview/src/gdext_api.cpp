#include "gdext_api.h"

namespace gox {

GdExtApi g_api;

namespace {
template <typename T>
bool load_proc(GDExtensionInterfaceGetProcAddress get_proc, const char *name, T &out) {
    out = reinterpret_cast<T>(get_proc(name));
    return out != nullptr;
}
} // namespace

bool GdExtApi::init(GDExtensionInterfaceGetProcAddress p_get_proc, GDExtensionClassLibraryPtr p_library) {
    get_proc = p_get_proc;
    library = p_library;

    bool ok = true;
    ok &= load_proc(p_get_proc, "classdb_register_extension_class4", classdb_register_extension_class4);
    ok &= load_proc(p_get_proc, "classdb_unregister_extension_class", classdb_unregister_extension_class);
    ok &= load_proc(p_get_proc, "classdb_register_extension_class_method", classdb_register_extension_class_method);
    ok &= load_proc(p_get_proc, "classdb_register_extension_class_signal", classdb_register_extension_class_signal);
    ok &= load_proc(p_get_proc, "classdb_construct_object2", classdb_construct_object2);
    ok &= load_proc(p_get_proc, "classdb_get_method_bind", classdb_get_method_bind);
    ok &= load_proc(p_get_proc, "object_set_instance", object_set_instance);
    ok &= load_proc(p_get_proc, "object_set_instance_binding", object_set_instance_binding);
    ok &= load_proc(p_get_proc, "object_method_bind_call", object_method_bind_call);
    ok &= load_proc(p_get_proc, "object_method_bind_ptrcall", object_method_bind_ptrcall);

    ok &= load_proc(p_get_proc, "variant_new_nil", variant_new_nil);
    ok &= load_proc(p_get_proc, "variant_new_copy", variant_new_copy);
    ok &= load_proc(p_get_proc, "variant_destroy", variant_destroy);
    ok &= load_proc(p_get_proc, "variant_get_type", variant_get_type);
    ok &= load_proc(p_get_proc, "get_variant_from_type_constructor", get_variant_from_type_constructor);
    ok &= load_proc(p_get_proc, "get_variant_to_type_constructor", get_variant_to_type_constructor);
    ok &= load_proc(p_get_proc, "variant_get_ptr_constructor", variant_get_ptr_constructor);
    ok &= load_proc(p_get_proc, "variant_get_ptr_destructor", variant_get_ptr_destructor);
    ok &= load_proc(p_get_proc, "variant_get_ptr_builtin_method", variant_get_ptr_builtin_method);

    ok &= load_proc(p_get_proc, "string_name_new_with_utf8_chars", string_name_new_with_utf8_chars);
    ok &= load_proc(p_get_proc, "string_new_with_utf8_chars_and_len", string_new_with_utf8_chars_and_len);
    ok &= load_proc(p_get_proc, "string_to_utf8_chars", string_to_utf8_chars);
    ok &= load_proc(p_get_proc, "packed_byte_array_operator_index", packed_byte_array_operator_index);

    ok &= load_proc(p_get_proc, "ref_set_object", ref_set_object);
    ok &= load_proc(p_get_proc, "ref_get_object", ref_get_object);
    ok &= load_proc(p_get_proc, "get_library_path", get_library_path);
    ok &= load_proc(p_get_proc, "print_warning", print_warning);
    ok &= load_proc(p_get_proc, "print_error", print_error);

    if (!ok) {
        return false;
    }

    string_dtor = variant_get_ptr_destructor(GDEXTENSION_VARIANT_TYPE_STRING);
    string_name_dtor = variant_get_ptr_destructor(GDEXTENSION_VARIANT_TYPE_STRING_NAME);
    pba_ctor = variant_get_ptr_constructor(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY, 0);
    pba_dtor = variant_get_ptr_destructor(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY);

    variant_from_bool = get_variant_from_type_constructor(GDEXTENSION_VARIANT_TYPE_BOOL);
    variant_from_int = get_variant_from_type_constructor(GDEXTENSION_VARIANT_TYPE_INT);
    variant_from_float = get_variant_from_type_constructor(GDEXTENSION_VARIANT_TYPE_FLOAT);
    variant_from_string = get_variant_from_type_constructor(GDEXTENSION_VARIANT_TYPE_STRING);
    variant_from_string_name = get_variant_from_type_constructor(GDEXTENSION_VARIANT_TYPE_STRING_NAME);
    variant_from_pba = get_variant_from_type_constructor(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY);
    variant_from_object = get_variant_from_type_constructor(GDEXTENSION_VARIANT_TYPE_OBJECT);

    variant_to_bool = get_variant_to_type_constructor(GDEXTENSION_VARIANT_TYPE_BOOL);
    variant_to_int = get_variant_to_type_constructor(GDEXTENSION_VARIANT_TYPE_INT);
    variant_to_float = get_variant_to_type_constructor(GDEXTENSION_VARIANT_TYPE_FLOAT);
    variant_to_string = get_variant_to_type_constructor(GDEXTENSION_VARIANT_TYPE_STRING);
    variant_to_object = get_variant_to_type_constructor(GDEXTENSION_VARIANT_TYPE_OBJECT);

    {
        ScopedStringName sn_resize("resize");
        pba_resize = variant_get_ptr_builtin_method(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY, sn_resize.cptr(), 848867239);
    }

    return string_dtor && string_name_dtor && pba_ctor && pba_dtor && pba_resize &&
           variant_from_bool && variant_from_int && variant_from_float &&
           variant_from_string && variant_from_string_name && variant_from_pba && variant_from_object &&
           variant_to_bool && variant_to_int && variant_to_float && variant_to_string && variant_to_object;
}

bool GdExtApi::init_scene_binds() {
    ScopedStringName sn_image("Image");
    ScopedStringName sn_create_from_data("create_from_data");
    ScopedStringName sn_set_data("set_data");
    ScopedStringName sn_image_texture("ImageTexture");
    ScopedStringName sn_create_from_image("create_from_image");
    ScopedStringName sn_set_image("set_image");
    ScopedStringName sn_update("update");
    ScopedStringName sn_object("Object");
    ScopedStringName sn_emit_signal("emit_signal");

    mb_image_create_from_data = classdb_get_method_bind(sn_image.cptr(), sn_create_from_data.cptr(), 299398494);
    mb_image_set_data = classdb_get_method_bind(sn_image.cptr(), sn_set_data.cptr(), 2740482212);
    mb_image_texture_create_from_image = classdb_get_method_bind(sn_image_texture.cptr(), sn_create_from_image.cptr(), 2775144163);
    mb_image_texture_set_image = classdb_get_method_bind(sn_image_texture.cptr(), sn_set_image.cptr(), 532598488);
    mb_image_texture_update = classdb_get_method_bind(sn_image_texture.cptr(), sn_update.cptr(), 532598488);
    mb_object_emit_signal = classdb_get_method_bind(sn_object.cptr(), sn_emit_signal.cptr(), 4047867050);

    return mb_image_create_from_data && mb_image_set_data &&
           mb_image_texture_create_from_image && mb_image_texture_set_image &&
           mb_image_texture_update && mb_object_emit_signal;
}

std::string gd_string_to_utf8(GDExtensionConstStringPtr p_str) {
    if (!p_str || !g_api.string_to_utf8_chars) {
        return {};
    }
    GDExtensionInt len = g_api.string_to_utf8_chars(p_str, nullptr, 0);
    if (len <= 0) {
        return {};
    }
    std::string out(static_cast<size_t>(len), '\0');
    g_api.string_to_utf8_chars(p_str, out.data(), len);
    return out;
}

std::string gd_variant_to_utf8(GDExtensionConstVariantPtr p_var) {
    if (!p_var) {
        return {};
    }
    if (g_api.variant_get_type(p_var) != GDEXTENSION_VARIANT_TYPE_STRING) {
        return {};
    }
    GdString s;
    g_api.variant_to_string(&s, const_cast<GDExtensionVariantPtr>(p_var));
    std::string out = gd_string_to_utf8(&s);
    g_api.string_dtor(&s);
    return out;
}

int64_t gd_variant_to_int(GDExtensionConstVariantPtr p_var) {
    if (!p_var) {
        return 0;
    }
    auto t = g_api.variant_get_type(p_var);
    if (t == GDEXTENSION_VARIANT_TYPE_INT) {
        int64_t v = 0;
        g_api.variant_to_int(&v, const_cast<GDExtensionVariantPtr>(p_var));
        return v;
    }
    if (t == GDEXTENSION_VARIANT_TYPE_FLOAT) {
        double d = 0.0;
        g_api.variant_to_float(&d, const_cast<GDExtensionVariantPtr>(p_var));
        return static_cast<int64_t>(d);
    }
    if (t == GDEXTENSION_VARIANT_TYPE_BOOL) {
        GDExtensionBool b = 0;
        g_api.variant_to_bool(&b, const_cast<GDExtensionVariantPtr>(p_var));
        return b ? 1 : 0;
    }
    return 0;
}

double gd_variant_to_double(GDExtensionConstVariantPtr p_var) {
    if (!p_var) {
        return 0.0;
    }
    auto t = g_api.variant_get_type(p_var);
    if (t == GDEXTENSION_VARIANT_TYPE_FLOAT) {
        double d = 0.0;
        g_api.variant_to_float(&d, const_cast<GDExtensionVariantPtr>(p_var));
        return d;
    }
    if (t == GDEXTENSION_VARIANT_TYPE_INT) {
        int64_t v = 0;
        g_api.variant_to_int(&v, const_cast<GDExtensionVariantPtr>(p_var));
        return static_cast<double>(v);
    }
    return 0.0;
}

bool gd_variant_to_bool(GDExtensionConstVariantPtr p_var) {
    if (!p_var) {
        return false;
    }
    auto t = g_api.variant_get_type(p_var);
    if (t == GDEXTENSION_VARIANT_TYPE_BOOL) {
        GDExtensionBool b = 0;
        g_api.variant_to_bool(&b, const_cast<GDExtensionVariantPtr>(p_var));
        return b != 0;
    }
    if (t == GDEXTENSION_VARIANT_TYPE_INT) {
        return gd_variant_to_int(p_var) != 0;
    }
    return false;
}

void gd_log_warn(const std::string &msg, const char *func) {
    if (g_api.print_warning) {
        g_api.print_warning(msg.c_str(), func, "goxrealm_webview", 0, 0);
    }
}

void gd_log_error(const std::string &msg, const char *func) {
    if (g_api.print_error) {
        g_api.print_error(msg.c_str(), func, "goxrealm_webview", 0, 0);
    }
}

} // namespace gox
